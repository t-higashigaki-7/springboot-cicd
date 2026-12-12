#!/usr/bin/env bash
# SSM Run Command で EC2 上の deploy.sh を実行し、終了まで待って結果を表示する
# 使い方: ssm-run.sh <deploy.sh に渡す引数>
# 必要な環境変数: INSTANCE_ID
set -euo pipefail

DEPLOY_ARG="$1"
: "${INSTANCE_ID:?INSTANCE_ID が未設定です}"
MAX_WAIT_LOOPS=90   # 10 秒 x 90 回 = 最大 15 分待つ

PARAMS=$(jq -n --arg c "/opt/app/bin/deploy.sh ${DEPLOY_ARG}" \
  '{commands: [$c], executionTimeout: ["900"]}')

COMMAND_ID=$(aws ssm send-command \
  --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript \
  --comment "GitHub Actions run ${GITHUB_RUN_ID:-local}" \
  --parameters "$PARAMS" \
  --query 'Command.CommandId' --output text)
echo "SSM command: $COMMAND_ID"

STATUS=Pending
for i in $(seq 1 "$MAX_WAIT_LOOPS"); do
  sleep 10
  # 送信直後は InvocationDoesNotExist が返ることがあるので Pending 扱いにする
  STATUS=$(aws ssm get-command-invocation \
    --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
    --query 'Status' --output text 2>/dev/null || echo Pending)
  echo "[$i] status: $STATUS"
  case "$STATUS" in
    Pending|InProgress|Delayed) ;;
    *) break ;;
  esac
done

echo "----- EC2 stdout -----"
aws ssm get-command-invocation --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
  --query 'StandardOutputContent' --output text || true
echo "----- EC2 stderr -----"
aws ssm get-command-invocation --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
  --query 'StandardErrorContent' --output text || true

if [ "$STATUS" != "Success" ]; then
  echo "::error::デプロイに失敗しました (status: $STATUS)"
  exit 1
fi
