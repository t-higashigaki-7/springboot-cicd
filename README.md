# springboot-cicd（Hello World のデプロイ確認用）

GitHub Actions から EC2 へ、ブルーグリーンでデプロイできることを確かめるための最小プロジェクトです。
アプリは DB を使わない Spring Boot の Hello World なので、**RDS がなくても**デプロイの流れを確認できます。

## 中身

| ファイル | 置き場所 | 内容 |
|---|---|---|
| `pom.xml`、`src/` | リポジトリ | Hello World アプリ（Spring Boot 4.1 / Java 25） |
| `.github/workflows/deploy.yml` | リポジトリ | ビルド → S3 にアップロード → SSM で EC2 の deploy.sh を実行 |
| `.github/scripts/ssm-run.sh` | リポジトリ | SSM にコマンドを送り、終わるまで待つ |
| `deploy/` | EC2 にコピー | deploy.sh、systemd、nginx の設定（手順書 6 章で配置） |
| `aws/` | IAM に貼り付け | ロールのポリシー（手順書 5 章で使用） |

## デプロイの流れ

```
main に push
  └ GitHub Actions
      ① mvn verify（ビルドとテスト）
      ② jar を S3 にアップロード
      ③ SSM Run Command で EC2 の /opt/app/bin/deploy.sh を実行
           EC2: 空いている側（8081 / 8082）で起動 → /actuator/health が UP
                → nginx の転送先を切り替え → 古い側を停止
```

## 手元での確認

JDK 25 と Maven が必要です。

```bash
mvn verify              # テスト 3 件（画面・API・ヘルスチェック）
mvn spring-boot:run     # http://localhost:8080/ を開く
```

| URL | 内容 |
|---|---|
| `/` | 「Hello, Deploy!」と、ポート・バージョン・コミット ID・起動時刻 |
| `/api/info` | 同じ内容を JSON で返す |
| `/actuator/health` | deploy.sh のヘルスチェック用 |

## 最初のデプロイまでにやること

RDS は作らなくて構いません。手順書のうち、次の章だけを行います。

| 手順書の章 | やること | 補足 |
|---|---|---|
| 1 章 | 事前準備 | |
| 2 章 | セキュリティグループ | **EC2 用（myapp-ec2-sg）だけ**作る |
| 3 章 | EC2 の作成 | |
| 4 章 | RDS の作成 | **飛ばす** |
| 5 章 | S3 と IAM | `aws/` の JSON を使う |
| 6 章 | EC2 の初期設定 | **6-4（DB ユーザー）は飛ばす**。6-5 の `app.env` は DB の行がコメントになっているのでそのままでよい。6-7（HTTPS）は後回しにして、まず `http://Elastic IP/` で確認してもよい |
| 7 章 | GitHub の設定 | 7-1 と 7-2 だけ（7-3 以降は DB を使うアプリ向け） |
| 8 章 | 初回デプロイと動作確認 | |

## 成功したかの確認

1. GitHub の Actions タブで「Build and Deploy」が緑になる
2. ブラウザで `http://Elastic IP/` を開くと **port: 8081** と表示される
3. もう一度 main に push する（README を 1 行変えるだけでよい）
4. 画面を再読み込みすると **port: 8082**、commit が新しいコミット ID に変わる

ここまでできれば、CI/CD とブルーグリーンの切り替えは動いています。

## うまくいかないとき

- ワークフローのログの「EC2 stdout」「EC2 stderr」に EC2 側の出力が出ます
- EC2 上では次のコマンドで確認できます（Session Manager でログインして `sudo -i`）

```bash
cat /opt/app/active_port
journalctl -u app@8081 -n 100 --no-pager
journalctl -u app@8082 -n 100 --no-pager
```

- エラーごとの原因は手順書 8-4 の表を参照してください
