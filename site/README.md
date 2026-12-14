# StoryDock landing page

Static page (HTML, CSS, a tiny JS file), no build step and no external requests.
Preview locally from the repository root: `python3 -m http.server -d site`, then open http://localhost:8000.
Publishing is done by the workflow `.github/workflows/pages.yml`, which deploys the `site/` folder on every push to `main` that changes it.
To enable it once: Settings → Pages → Source: GitHub Actions.
