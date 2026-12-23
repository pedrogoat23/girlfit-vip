# GirlFit · Página da bio

Página da bio: https://girlfit-vip.vercel.app/ (também em https://pedrogoat23.github.io/girlfit-vip/)

Use `?origem=tiktok` ou `?origem=instagram` no link de cada bio pra saber de onde cada uma veio.

- Página estática (`index.html`), sem build. Links do TikTok/Instagram ficam no `CONFIG`, no topo do `<script>`.
- Salva na tabela `lista_vip` do Supabase do GirlFit pela função `entrar_lista_vip` (só insere). SQL em `supabase/lista_vip.sql`.
- A chave da página é a publishable (pública). Nenhuma chave secreta aqui.

Desde 23/12/2026 o `index.html` mostra o app e leva pra App Store. A lista VIP antiga ficou em `lista.html`.

`plano/` é o Plano SHAPE: o link que vai no direct de quem comenta SHAPE nos Reels.
