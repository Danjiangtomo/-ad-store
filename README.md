# AD STORE（広告ストア）

商品・サービスの広告を「探す」ためのストア型Webアプリです。

## 現在の構成
- `index.html`：スマートフォン・PC対応のフロントエンド
- Supabase Auth：メールアドレスとパスワードによる登録・ログイン
- Supabase Database：広告、企業利用申請、お気に入り、スタンプ
- Supabase Storage：広告画像・動画
- Supabase Edge Function：企業利用申請の審査通知と審査ページ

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
- これは初期プロトタイプです。公開前に認証メール設定、RLS、審査権限、利用規約・プライバシーポリシー、実機テストを確認してください。
- 決済、広告料金請求、クーポン交換、レビュー投稿UI、管理者向け広告審査画面はまだ実装していません。
