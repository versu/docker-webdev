# SQL Server フルバックアップからの復元手順

このドキュメントでは、SQL Serverのフルバックアップファイル（`.bak`）から、Docker環境のSQL Serverにデータベースを復元する手順を説明します。

## 復元手順の概要

### 1. SSMSでフルバックアップを取得

1. SQL Server Management Studio (SSMS)で対象データベースを右クリック
2. **タスク** → **バックアップ** を選択
3. **バックアップの種類**: 「完全」を選択
4. バックアップ先のファイル名を指定

### 2. ⚠️ 重要な注意点: バックアップファイルの管理

同じ`.bak`ファイルに複数回バックアップを実行すると、**バックアップセットが順番に追記**されます。

この場合、復元時に`WITH FILE = 2`のようにバックアップセット番号を指定する必要があり、管理が煩雑になります。

**推奨**: 毎回**新しいファイル名**でバックアップを取得する

**例**:

- ❌ **悪い例**: `backup.bak`に毎回上書き/追記
- ✅ **良い例**: `psbee-dev-full-bk-20251018.bak`のように日時を含める

### 3. バックアップファイルをDockerボリュームに配置

- プロジェクトの`data/sqlserver/`ディレクトリに`.bak`ファイルを配置
- コンテナ内では`/var/bak/`にマウントされます（`docker-compose.yml`で設定）

---

## 手順（詳細版）

対話的にsqlcmdで復元する方法です。各ステップを確認しながら進められます。

### 0. 事前準備

バックアップファイルを配置:

```bash
# プロジェクトルートで実行
# data/sqlserverディレクトリに.bakファイルを配置
cp /path/to/backup.bak data/sqlserver/
```

### 1. Docker環境の確認

```bash
# SQL Serverコンテナが起動しているか確認
docker compose ps

# 起動していない場合
docker compose up -d sqlserver
```

### 2. sqlserverにログイン

```bash
# コンテナに入らずに直接sqlcmdを実行
docker exec -it docker-webdev-sqlserver-1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P test123! -C
```

**ポイント**:

- `-C`オプション: SSL証明書を信頼（開発環境の自己署名証明書対応）
- このオプションがないと「certificate verify failed」エラーが発生します

接続に成功すると、`1>`プロンプトが表示されます。

### 3. 論理ファイル名の確認

復元する前に、バックアップファイル内の**論理ファイル名**を確認する必要があります。

`1>`プロンプトが表示されたら、以下を**1行ずつ入力**してEnterを押します：

```sql
RESTORE FILELISTONLY
FROM DISK = '/var/bak/psbee-dev-full-bk-20251018.bak';
GO
```

**複数行の入力方法**:

```
1> RESTORE FILELISTONLY          [Enter]
2> FROM DISK = '/var/bak/psbee-dev-full-bk-20251018.bak';  [Enter]
3> GO                             [Enter]
```

- 各行を入力してEnterを押すと、`2>`, `3>`...とプロンプト番号が変わります
- 最後に`GO`を入力すると、コマンドが実行されます
- コピー＆ペーストする場合は、**GOも含めて**ペーストしてください

**出力から以下を確認**：


| 列名          | 確認内容       | 例                                     |
| --------------- | ---------------- | ---------------------------------------- |
| `LogicalName` | 論理ファイル名 | `PsBee-Dev`, `PsBee-Dev_log`           |
| `Type`        | ファイル種別   | D（データファイル）、L（ログファイル） |

この`LogicalName`の値を次のステップで使用します。

### 4. データベースの復元実行

確認した論理ファイル名を使って、復元コマンドを実行します。

```sql
RESTORE DATABASE [PsBee-Stg]
FROM DISK = '/var/bak/psbee-dev-full-bk-20251018.bak'
WITH MOVE 'PsBee-Dev' TO '/var/opt/mssql/data/PsBee-Stg.mdf',
     MOVE 'PsBee-Dev_log' TO '/var/opt/mssql/data/PsBee-Stg_log.ldf',
     REPLACE,
     RECOVERY;
GO
```

**パラメータ説明**:


| パラメータ                     | 説明                                                     |
| -------------------------------- | ---------------------------------------------------------- |
| `RESTORE DATABASE [PsBee-Stg]` | 復元後のデータベース名（任意の名前を指定可能）           |
| `FROM DISK`                    | バックアップファイルのパス                               |
| `MOVE '論理ファイル名'`        | 手順3で確認した**実際の論理ファイル名**を指定            |
| `TO '物理ファイルパス'`        | 復元先の物理ファイルパス（`.mdf`はデータ、`.ldf`はログ） |
| `REPLACE`                      | 既存の同名データベースがあれば上書き                     |
| `RECOVERY`                     | 復元後すぐに使用可能な状態にする                         |

**⚠️ 重要**: `MOVE`句の論理ファイル名は、必ず手順3で確認した値を使用してください。

---

## 手順（ワンライナー版）

複数行のSQLコマンドをファイルにまとめて一度に実行する方法です。自動化やスクリプト化に適しています。

### 1. restore.sqlファイルの作成

`data/sqlserver/restore.sql`ファイルを作成します：

```sql
-- データベースの復元
RESTORE DATABASE [PsBee-Stg]
FROM DISK = '/var/bak/psbee-dev-full-bk-20251018.bak'
WITH MOVE 'PsBee-Dev' TO '/var/opt/mssql/data/PsBee-Stg.mdf',
     MOVE 'PsBee-Dev_log' TO '/var/opt/mssql/data/PsBee-Stg_log.ldf',
     REPLACE,
     RECOVERY;
GO
```

**ポイント**:

- ファイルは`data/sqlserver/`ディレクトリに配置（コンテナ内では`/var/bak/`にマウント）
- 論理ファイル名は事前に確認した値を使用

### 2. ワンライナーコマンドで実行

```powershell
docker exec -i docker-webdev-sqlserver-1 bash -c "/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'test123!' -C -i /var/bak/restore.sql"
```

**オプション説明**:


| オプション                | 説明                                                  |
| --------------------------- | ------------------------------------------------------- |
| `-i /var/bak/restore.sql` | 指定したSQLファイルを実行                             |
| `-C`                      | SSL証明書を信頼（自己署名証明書対応）                 |
| `bash -c`                 | bashシェル経由で実行（パスワードの特殊文字`!`に対応） |

このコマンドを実行すると、`restore.sql`内の全てのSQLコマンドが順番に実行されます。

---

## トラブルシューティング

### バックアップセットが複数ある場合

同じ`.bak`ファイルに複数回バックアップした場合、以下のコマンドでバックアップセット一覧を確認：

```sql
RESTORE HEADERONLY
FROM DISK = '/var/bak/backup.bak';
GO
```

出力の`Position`列で各バックアップセットの番号を確認します。

**例**:

```
Position  BackupType  DatabaseName    BackupStartDate
--------  ----------  --------------  ----------------
1         1           PsBee-Dev       2025-10-01 10:00:00
2         1           PsBee-Dev       2025-10-18 15:30:00  ← 最新のフルバックアップ
```

`WITH FILE = N`で目的のバックアップセットを指定して復元：

```sql
RESTORE DATABASE [PsBee-Stg]
FROM DISK = '/var/bak/backup.bak'
WITH FILE = 2,  -- 2番目のバックアップセットを使用
     MOVE '論理データファイル名' TO '/var/opt/mssql/data/PsBee-Stg.mdf',
     MOVE '論理ログファイル名' TO '/var/opt/mssql/data/PsBee-Stg_log.ldf',
     REPLACE,
     RECOVERY;
GO
```

**推奨**: このような複雑さを避けるため、毎回新しいファイル名でバックアップを取得してください。

### よくあるエラーと対処法

#### 1. SSL証明書エラー

**エラーメッセージ**:

```
Sqlcmd: Error: Microsoft ODBC Driver 18 for SQL Server : SSL Provider: [error:0A000086:SSL routines::certificate verify failed:self-signed certificate].
```

**原因**: SQL Server 2022とmssql-tools18はデフォルトで暗号化接続を要求しますが、Docker環境は自己署名証明書を使用しています。

**対処法**: sqlcmdコマンドに`-C`オプションを追加

```bash
/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P test123! -C
```

#### 2. 論理ファイル名の不一致

**エラーメッセージ**:

```
データベース "PsBee-Stg" は存在しません。完全バックアップまたはプライマリ ファイルのファイル バックアップを復元する場合に限り、RESTORE でデータベースを作成できます。
```

**原因**: `MOVE`句で指定した論理ファイル名が、バックアップファイル内の実際の論理ファイル名と一致していません。

**対処法**: `RESTORE FILELISTONLY`で正しい論理ファイル名を確認

```sql
RESTORE FILELISTONLY
FROM DISK = '/var/bak/your-backup.bak';
GO
```

出力の`LogicalName`列の値を`MOVE`句で使用してください。

#### 3. バックアップの種類エラー

**エラーメッセージ**:

```
RESTORE DATABASE が異常終了しています。
```

**原因**:

- バックアップファイルが「ログバックアップ」や「差分バックアップ」である
- または、複数のバックアップセットがあり、正しいセットを指定していない

**対処法**: バックアップの種類を確認

```sql
RESTORE HEADERONLY
FROM DISK = '/var/bak/your-backup.bak';
GO
```

`BackupType`列を確認：

- **1** = フルバックアップ ✅
- **2** = トランザクションログバックアップ ❌
- **5** = 差分バックアップ ❌

新規データベースを作成する場合は、必ずフルバックアップ（`BackupType = 1`）を使用してください。

---

## まとめ

### 重要なポイント

1. ✅ **SSMSでバックアップを取る際は、毎回新しいファイル名を使用**
2. ✅ **復元前に必ず`RESTORE FILELISTONLY`で論理ファイル名を確認**
3. ✅ **sqlcmdコマンドには`-C`オプションを追加（SSL証明書対応）**
