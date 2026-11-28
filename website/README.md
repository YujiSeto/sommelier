# Sommelier website

Static site served by GitHub Pages from this folder.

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
  buyMeACoffee: "https://www.buymeacoffee.com/your-handle"
};
```

The **Buy Me a Coffee** button is hidden until `buyMeACoffee` is set, so the
site never sends anyone to a placeholder or someone else's page.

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

`assets/library.jpg` is a capture of Sommelier 0.6.1. Replace it with a fresh
capture when the Library UI changes; keep the 1600 px width and JPEG quality
around 82.
