# dreamwork website

[Starlight](https://starlight.astro.build) site with the guides and the API reference.

The API pages are generated from the LuaLS meta, `src/content/docs/api` and
`src/generated/api-sidebar.json` are not tracked:

```sh
nix run .#docs          # meta + API pages + site into build/docs
```

or by hand from the repository root:

```sh
python3 .github/scripts/generate_meta.py --output build/meta
python3 .github/scripts/generate_docs.py --format starlight --input build/meta \
  --output website/src/content/docs/api --sidebar website/src/generated/api-sidebar.json
cd website && npm ci && npm run dev
```

Hand-written pages go into `src/content/docs`, the look of the API pages lives in `src/styles/api.css`.
`DREAMWORK_VERSION` (a tag like `v1.2.3`) shows the release badge next to the title,
`DOCS_SITE` / `DOCS_BASE` set the public URL (pass the same base to `generate_docs.py --base-path`).
