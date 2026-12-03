# Sommelier website

Static site served by GitHub Pages from this folder. Developed by
[YujiSeto](https://yujiseto.github.io/en/).

- `index.html` — landing page
- `styles.css` — styles
- `app.js` — sponsor links, copy button, mobile nav
- `config.js` — GitHub/Sponsors/Buy Me a Coffee URLs
- `assets/` — app icon, Library screenshot, social image

## Sponsor links

Edit `config.js`:

```js
window.SOMMELIER_SITE = {
  github: "https://github.com/YujiSeto/sommelier",
  releases: "https://github.com/YujiSeto/sommelier/releases/latest",
  sponsors: "https://github.com/sponsors/YujiSeto",
  buyMeACoffee: "https://buymeacoffee.com/yujiseto"
};
```

The **Buy Me a Coffee** button is enabled with the project's page:
<https://buymeacoffee.com/yujiseto>. GitHub funding uses the same handle in
`.github/FUNDING.yml`.

## Local preview

```bash
cd website
python3 -m http.server 8080
# open http://localhost:8080/
```

## Deploy

The `.github/workflows/pages.yml` workflow publishes this folder with GitHub
Pages. In the repository: **Settings → Pages → Build and deployment → GitHub
Actions**. The workflow also runs on pushes to `main` that touch `website/`.

The expected URL is <https://yujiseto.github.io/sommelier/>.

## Screenshots

`assets/library.jpg` is a window-only capture (no shadow) of Sommelier 0.6.4.
Replace it with a fresh capture when the Library UI changes; keep the 1600 px
width and JPEG quality around 82.

## Social card

`assets/social-card.jpg` is a 1200×630 Open Graph image rendered from
`social-card.html`. To regenerate it with Chrome:

```bash
cd website
python3 -m http.server 8099 &
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --no-sandbox --hide-scrollbars \
  --force-device-scale-factor=1 --window-size=1200,630 \
  --virtual-time-budget=2500 --user-data-dir=/tmp/sommelier-social \
  --screenshot="$PWD/assets/social-card.png" \
  "http://127.0.0.1:8099/social-card.html"
sips -s format jpeg -s formatOptions 88 \
  assets/social-card.png --out assets/social-card.jpg
```

The page references `assets/social-card.jpg` with Open Graph, Twitter and
dimension/type/alt tags.
