# 計画00009の必要性評価とプラグイン検証結果

2026-11-08。対象はRedmine 7.0.3 / RedMica 4.1.8、Ruby 4.0.9、PostgreSQL 18.4、Linux amd64。

## 結論

計画00009を全面的に再実行する必要はなかった。00010/00011で同一image/sourceの
導入・機能・アセット・再起動・個別除去/再導入・復元を検証済みだったためである。
追加で必要だったのは、未整理の版/依存/ライセンス情報の集約と、従来版から検証対象版への
**実際のプラグイン版更新**の確認である。この2点を実施し、両flavorで成功した。
Dockerfileやランタイムへの追加修正、新しい未承認版の採用は不要だった。

| 項目 | 必要性と対応 | 証拠 |
|---|---|---|
| 4件同時の新規導入・migration・代表機能 | 再実行不要。同一入力の成功結果を継承 | [00010の記録](REDMINE70.md)、[00011の記録](RUBY40-REDMINE70.md) |
| Ruby4対応・native Gem・通知・性能 | 再実行不要。両flavorで検証済み | 00011、[測定JSON](results/ruby40-2026-11-08.json) |
| 内容変更・個別除去/再導入・他機能/DB保持 | 再実行不要。合成CSS更新と各pluginの除去試験が成功済み | 00011のlifecycle試験 |
| 同版dump/restore・再起動/再作成 | 再実行不要。現在の4件と同じimageで成功済み | 00011のPostgreSQL統合試験 |
| 版・依存・migration・ライセンス・配置手順 | 整理が必要。本書へ集約 | ローカルのinit.rb、Gemfile、README、migration、licenseファイル |
| Checklists 4.0.2→4.1.1 / View Customize 3.5.4→3.6.0 | 追加試験が必要。内容変更だけでは旧版データの引継ぎを証明できないため実施 | `test/plugin-upgrade.sh`、両flavor終了0 |

`redmine-osaka-plugin/AGENTS.md`の4.0.2 / 3.5.4は従来運用版であり、ユーザーが検証用に
承認した配置済み4.1.1 / 3.6.0と区別する。本作業は本番更新を実施していない。

## 固定した入力と棚卸し

以下の宣言はローカル同梱ファイルで確認した。下限の宣言と今回実証した組み合わせを混同しない。
今回の実証範囲は冒頭の2flavorと4版である。

| プラグイン | 検証版 | 宣言・同梱説明 | 追加runtime Gem | DB migration |
|---|---|---|---|---|
| Checklists Light | 4.1.1 | init.rb: Redmine >=5.0、redmineup >=1.1.12。Ruby下限の個別宣言なし | redmineup（実版1.1.18） | 7ファイル、checklistsとtemplate関連2テーブル |
| Logs | 0.4.0 | init.rb: Redmine >=6.0。README: Ruby3.1以上 | Gemfileなし | なし |
| Theme Changer | 0.7.1 | init.rb: Redmine >=5.0。README: Ruby >=3.0 | runtime Gemfileなし（Gemfile_for_testは開発用） | 1ファイル、theme_changer_user_settings |
| View Customize | 3.6.0 | init.rb/README: Redmine >=4.0。Ruby下限の個別宣言なし | 3.6.0にGemfileなし | 8ファイル、view_customizes |

ソース識別情報:

- Checklists 4.0.2 SHA256: `e0212757076a5af220241b00ee16cd7b4e4c6533e6c598a6aded0581ea0acaa9`。
- Checklists 4.1.1 SHA256: `755ac168e843e2b5a9d386bad906b124285ef1d2aaed58916a0f3e7fc708c6f3`。
  相対パスで全通常ファイルをPythonの`sorted`順に並べ、各行を
  `SHA256(file) + '  ' + relative_path + '\n'`としたUTF-8一覧をさらにSHA256にする。
- Logs 0.4.0: `b94296d24c54d118feec5aaa2e239fd7048ebd6b`。
- Theme Changer 0.7.1: `70c27b22ce2e894623a1ad60fdb7adf38c46099d`。
- View Customize 3.5.4: tag `v3.5.4`、commit `b604b6cced34295d1b4570d8c5891ff2a8056922`。
- View Customize 3.6.0: `cdec221825f0a29c3babe2aa501e062fecbdc97a`。

同梱ライセンスの記載:

- Checklistsの`doc/LICENSE`はRuby部分をGPLv2、CSS/JS/画像/文書を独自ライセンスと記載する。
  一部RubyファイルのヘッダーにはGPLv3以降の記載もあるため、配布物全体を一律GPLと要約しない。
- Logsは`GPL.txt`とREADMEがGPLv2、`init.rb`がv2以降を記載する。
- Theme Changerは`GPL.txt`およびREADME/ヘッダーがGPLv2系・v2以降を記載する。
- View Customizeは`LICENSE`にGPLv2本文、README.ja.mdにv2以降を記載する。

本作業は原本とライセンス記載を変更していない。pluginソースはローカル入力から専用volumeへ
コピーし、公開CI・application imageレイヤー・リポジトリの成果物に同梱しない既存方式を使った。

## 版更新で確認した差分

Checklistsは4.1.0でpatchのinclude→prepend切替、4.1.1で履歴や互換処理等の変更がある。
4.0.2と4.1.1のmigration IDは同じ7件で、007の基底クラス指定が整理されている。
新規migration IDは増えていない。

View Customizeは3.5.4の`activerecord-compatible_legacy_migration`依存宣言を3.6.0で削除し、
既存8件のmigrationを`ActiveRecord::Migration[4.2]`基底へ変更している。
新規migration IDはない。旧データを保持した更新時に、既存テーブルを再作成しないことを確認した。

新版ソースは**pluginディレクトリ全体を置換**して配置する。これにより新版で削除された
View CustomizeのGemfileやChecklistsの旧互換パッチが残らない。
データ側のpluginソースに旧ファイルが残っている場合、runtimeのrsyncだけでは新版から消えた
ファイルを判別できないため、配布元ソースを完全に置き換える手順が重要である。

## 追加した試験と結果

```sh
export PLUGIN_ROOT=/absolute/path/to/redmine-osaka-plugin
./test/plugin-upgrade.sh docker-redmine-test:plan00007-redmine \
  docker-redmine-test:plan00011-redmine redmine 6.1.6 7.0.3
./test/plugin-upgrade.sh docker-redmine-test:plan00010-redmica \
  docker-redmine-test:plan00011-redmica redmica 4.1.8 4.1.8
```

旧imageはRuby3.4.9、対象imageはRuby4.0.9。image IDは上記00010/00011の記録と同じで、
今回の追加ビルドは行っていない。各実行は次の順に確認し、終了0だった。

1. Checklists4.0.2 / View Customize3.5.4と、固定版Logs/Theme Changerを専用volumeへ配置。
   View Customize旧版は`git archive`で固定tagから読み出し、checkoutを変更しない。
2. 旧版でplugin migrationを実行し、日本語issue/wiki、権限、添付、checklist、theme、
   HTMLカスタマイズ、plugin設定を作成し、HTTPで確認。
3. appを停止し、承認済み新版本体を配置して対象imageへ更新。通常のmigrationとbundle更新を実行。
4. pluginテーブルの列定義・既存データ・設定が同一であること、既存migration IDの保持、
   新版で削除されたファイルの除去を確認。Redmine本体の6.1.6→7.0.3 migrationは別途進む。
5. 再起動後も4pluginの代表機能・日本語データ・権限・添付HTTP配信を再確認。

追加ログは`/tmp/plan00009-upgrade-{redmine,redmica}.log`。
通常検証は`/tmp/plan00009-verify.{json,stderr}`に保存する。
各試験は一意なCompose projectと専用DB/volumeを使い、host portを公開せず、終了時に自分の
リソースだけを削除する。元のpluginソース・本番DB/配置・既存運用データは操作しない。

## 配置・更新手順への引継ぎ

- 停止前にDB・添付・plugin設定を含むbackupと、環境変数/独自config等を保全する。
  runtime archiveの範囲は[復旧記録](REDMINE70.md)を参照する。
- `data/plugins/`配下の名前は`redmine_checklists`、`redmine_logs`、
  `redmine_theme_changer`、`view_customize`とする。ローカルのリポジトリ名をそのまま使わず、
  上記の正規名に配置する。
- 旧pluginソースをplugins外へ退避して新版本体へ置換し、対象imageで通常起動する。
  実行中の同一imageで更新する場合の入口は`redmine-install-plugins`で、migration後にPumaを再起動する。
- checklist、theme、customization、管理者Logs画面、日本語issue/添付と再起動を確認する。
  復旧には更新前backupと対応する旧imageを用意する。

今回の代表データでは追加互換修正は不要だった。本番固有のカスタマイズ・実データ・異なるGemロック、
他plugin版や他CPUの保証には拡張しない。本番への配置更新は別作業である。
