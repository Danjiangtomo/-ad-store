# AD STORE（広告ストア）

商品・サービスの広告を「探す」ためのストア型Webアプリです。

## 現在の構成
- `index.html`：スマートフォン・PC対応のフロントエンド
- Supabase Auth：メールアドレスとパスワードによる登録・ログイン
- Supabase Database：広告、企業利用申請、口コミ、コミュニティ、通報、検索トレンド、スタンプ
- Supabase Storage：広告画像・動画
- Supabase Edge Function：企業利用申請の審査・権限付与・メール通知

## GitHub Pagesで公開する
1. GitHubでこのリポジトリを開く
2. **Settings → Pages** を開く
3. **Build and deployment** の Source を **Deploy from a branch** にする
4. Branch を **main**、Folder を **/(root)** にして Save
5. 数分待って表示される公開URLを開く

mainブランチのルートにある `index.html` がトップページです。以後、mainに変更をコミットするとPagesにも反映されます。

## 注意
- ブラウザに置くのはSupabaseのpublishable keyだけです。service_role / secret keyは絶対にフロントエンドへ置かないでください。
- 広告掲載は企業利用申請の承認後に利用できます。
- 広告は運営の審査で承認されたものだけが一般利用者向け一覧に表示されます。
- 現在はWebアプリ／PWAです。ネイティブAndroid/iOSアプリではありません。
- 公開前に認証メール設定、RLS、審査権限、利用規約・プライバシーポリシー、実機テスト、バックアップ・復元手順を確認してください。
- Supabase Authの「Leaked password protection」はDashboardで有効化してください。
- 決済・広告料金請求は未実装です。クーポンはコード付与・表示までで、利用先の決済連携は未実装です。
- データベース変更は `supabase/migrations/` にSQLを記録してください。
