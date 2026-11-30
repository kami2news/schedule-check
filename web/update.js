// アプリ（Dart）から呼ぶ、新しいバージョンの確認と更新。window.scheduleUpdate に置く
(function () {
  'use strict';
  window.scheduleUpdate = {
    // 公開中のいちばん新しいバージョン（ビルドの ID）。取れなければ ''
    latest: async () => {
      try {
        const r = await fetch('version.json?t=' + Date.now(), { cache: 'no-store' });
        if (!r.ok) return '';
        const j = await r.json();
        return String(j.build || '');
      } catch (_) {
        return '';
      }
    },
    // ブラウザが持っている古い入口のファイルを取り直してから、読み込み直す
    apply: async () => {
      const urls = ['./', 'index.html', 'flutter_bootstrap.js', 'manifest.json'];
      await Promise.all(urls.map((u) => fetch(u, { cache: 'reload' }).catch(() => {})));
      location.reload();
    },
  };
})();
