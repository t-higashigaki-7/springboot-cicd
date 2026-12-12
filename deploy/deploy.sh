#!/usr/bin/env bash
# EC2 内ブルーグリーンデプロイ
#
# 使い方（root で実行。GitHub Actions からは SSM Run Command 経由で呼ばれる）
#   deploy.sh s3://bucket/releases/<sha>/app.jar   新しい jar を空いている側に入れて切り替える
#   deploy.sh rollback                              空いている側に残っている前回の jar に戻す
#
# 配置
#   /opt/app/bin/deploy.sh          このスクリプト
#   /opt/app/8081/app.jar           ブルー側の jar
#   /opt/app/8082/app.jar           グリーン側の jar
#   /opt/app/active_port            現在 nginx が転送しているポート
#   /etc/nginx/conf.d/app-upstream.conf   nginx の転送先（このスクリプトが書き換える）
#   /etc/systemd/system/app@.service       ポート番号をインスタンス名にした systemd ユニット

set -euo pipefail

APP_HOME=/opt/app
APP_USER=app
PORTS=(8081 8082)
ACTIVE_FILE="${APP_HOME}/active_port"
UPSTREAM_CONF=/etc/nginx/conf.d/app-upstream.conf
HEALTH_PATH=/actuator/health
HEALTH_TIMEOUT=${HEALTH_TIMEOUT:-180}   # 起動を待つ最大秒数
DRAIN_SECONDS=15     # 切り替え後、旧側の処理中リクエストが終わるのを待つ秒数

log() { echo "[$(date '+%F %T')] $*"; }

if [ $# -ne 1 ]; then
  echo "usage: $0 <s3-uri-of-jar> | rollback" >&2
  exit 2
fi
ARG="$1"

# --- 現在のポートと、次に使うポートを決める ---
CURRENT=""
if [ -f "$ACTIVE_FILE" ]; then
  CURRENT=$(cat "$ACTIVE_FILE")
fi
if [ "$CURRENT" = "${PORTS[0]}" ]; then
  NEXT=${PORTS[1]}
else
  NEXT=${PORTS[0]}
fi
log "active: ${CURRENT:-none} -> next: ${NEXT}"

# --- 次のポートに jar を用意する ---
mkdir -p "${APP_HOME}/${NEXT}"
if [ "$ARG" = "rollback" ]; then
  if [ ! -f "${APP_HOME}/${NEXT}/app.jar" ]; then
    log "ERROR: ${APP_HOME}/${NEXT}/app.jar がないため戻せません"
    exit 1
  fi
  log "rollback: ${NEXT} に残っている jar で起動します"
else
  TMP_JAR=$(mktemp "${APP_HOME}/${NEXT}/app.jar.XXXXXX")
  log "download: ${ARG}"
  aws s3 cp "$ARG" "$TMP_JAR" --only-show-errors
  # 待機側の jar は「1 つ前のバージョン」なので、失敗時に戻せるよう退避しておく
  if [ -f "${APP_HOME}/${NEXT}/app.jar" ]; then
    cp -p "${APP_HOME}/${NEXT}/app.jar" "${APP_HOME}/${NEXT}/app.jar.prev"
  fi
  mv -f "$TMP_JAR" "${APP_HOME}/${NEXT}/app.jar"
fi
chown -R "${APP_USER}:${APP_USER}" "${APP_HOME}/${NEXT}"

# 起動に失敗したとき、待機側の jar を元に戻す（ロールバック用の 1 世代前を壊さないため）
restore_standby_jar() {
  if [ "$ARG" != "rollback" ] && [ -f "${APP_HOME}/${NEXT}/app.jar.prev" ]; then
    mv -f "${APP_HOME}/${NEXT}/app.jar.prev" "${APP_HOME}/${NEXT}/app.jar"
  fi
}

# --- 次のポートで起動する（前回の残りが動いていれば止めてから） ---
systemctl stop "app@${NEXT}" 2>/dev/null || true
systemctl start "app@${NEXT}"

# --- ヘルスチェック ---
log "health check: http://127.0.0.1:${NEXT}${HEALTH_PATH}"
deadline=$((SECONDS + HEALTH_TIMEOUT))
until curl -sf "http://127.0.0.1:${NEXT}${HEALTH_PATH}" | grep -q '"status":"UP"'; do
  if [ $SECONDS -ge $deadline ] || ! systemctl is-active --quiet "app@${NEXT}"; then
    log "ERROR: ${NEXT} が起動しませんでした。切り替えずに終了します"
    journalctl -u "app@${NEXT}" -n 50 --no-pager || true
    systemctl stop "app@${NEXT}" || true
    restore_standby_jar
    exit 1
  fi
  sleep 3
done
log "${NEXT} is UP"

# --- nginx の転送先を切り替える（設定が壊れていたら元に戻す） ---
BACKUP=""
if [ -f "$UPSTREAM_CONF" ]; then
  BACKUP=$(mktemp)
  cp "$UPSTREAM_CONF" "$BACKUP"
fi
cat > "${UPSTREAM_CONF}.tmp" <<EOF
# deploy.sh が書き換えるファイルです。手で編集しないでください
upstream app_backend {
    server 127.0.0.1:${NEXT};
    keepalive 16;
}
EOF
mv -f "${UPSTREAM_CONF}.tmp" "$UPSTREAM_CONF"

if ! nginx -t 2>&1; then
  log "ERROR: nginx の設定エラー。転送先を元に戻します"
  if [ -n "$BACKUP" ]; then cp "$BACKUP" "$UPSTREAM_CONF"; else rm -f "$UPSTREAM_CONF"; fi
  systemctl stop "app@${NEXT}" || true
  restore_standby_jar
  exit 1
fi
systemctl reload nginx
echo "$NEXT" > "$ACTIVE_FILE"
[ -n "$BACKUP" ] && rm -f "$BACKUP"
log "nginx switched to ${NEXT}"

# --- OS 再起動時に起動する側を切り替える ---
systemctl enable "app@${NEXT}" --quiet
if [ -n "$CURRENT" ]; then
  systemctl disable "app@${CURRENT}" --quiet || true
fi

# --- 旧側を止める（jar はロールバック用に残す） ---
if [ -n "$CURRENT" ]; then
  log "draining ${CURRENT} for ${DRAIN_SECONDS}s"
  sleep "$DRAIN_SECONDS"
  systemctl stop "app@${CURRENT}" || true
  log "stopped ${CURRENT} (jar は ${APP_HOME}/${CURRENT}/app.jar に残っています)"
fi

log "deploy finished: active port ${NEXT}"
