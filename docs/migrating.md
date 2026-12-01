# Migrating

[Back to the README](../README.md)

`rspack:migrate` moves an app from importmap-rails or jsbundling-rails to Rspack in one command:

```bash
git commit -am "Before rspack"   # rspack:migrate refuses to run on a dirty tree (RSPACK_FORCE=1 to override)
bin/rails rspack:migrate
git diff                         # review what changed
bin/dev
```

`rspack:install` does not do this: on an app that uses importmap-rails or jsbundling-rails it stops before changing anything and asks you to run `rspack:migrate`, since the app's imports would not build.

When it finishes, it lists any remaining lines that mention importmap or jsbundling, so you can check them by hand.

Shakapacker and Webpacker apps are not migrated automatically: `rspack:migrate` stops on them. [From Webpacker or Shakapacker](#from-webpacker-or-shakapacker) lists what to change by hand.

## From importmap-rails

- Every `pin` in `config/importmap.rb` becomes an npm dependency. Versions recorded by importmap (`# @1.2.3` or jspm URLs) are kept. Gem-served pins such as Turbo install the latest npm release.
- `javascript_importmap_tags` is replaced with `rspack_javascript_tag` in each layout or layout partial that called it, and the generated `controllers/index.js`, which needs importmap's `stimulus-loading`, with one that registers the controllers through Rspack ([Stimulus](guide.md#stimulus)).
- `config/importmap.rb`, `bin/importmap`, vendored packages, the `importmap-rails` gem, `stale_when_importmap_changes` and the `bin/importmap audit` CI step are removed.
- Bare imports of app code (`import "controllers/application"`) keep working through `resolve.modules`.

## From jsbundling-rails

For esbuild, webpack and rollup setups.

- The `jsbundling-rails` gem, the old bundler package and its config file are removed. `Procfile.dev` runs the Rspack dev server.
- `javascript_include_tag "application"` becomes `rspack_javascript_tag`.
- Extra entry files in the root of `app/javascript/` are listed so you can move them to `app/javascript/entrypoints/`.

## From Webpacker or Shakapacker

rspack_rails does not read `config/webpacker.yml` or `config/shakapacker.yml`, and `rspack:install` does not move anything. It warns when it finds either file, or `@rails/webpacker` or `shakapacker` in `package.json`, and lists the pack helpers still in your views. `bin/rails rspack:doctor` reports the same list.

Entries are the one thing you have to port yourself. The generated `rspack.config.mjs` builds `app/javascript/application.*` and the files in `app/javascript/entrypoints/`, not `app/javascript/packs/`. Move each pack into `entrypoints/` (the file name is the entry name), or add the entries to `rspack.config.mjs`.

Replace the helpers:

| Webpacker / Shakapacker | rspack_rails |
|---|---|
| `javascript_pack_tag "x"` | `rspack_javascript_tag "x"` |
| `stylesheet_pack_tag "x"` | `rspack_stylesheet_tag "x"` |
| `asset_pack_path "images/x.png"` | `rspack_asset_path "x.png"` |
| `image_pack_tag "images/x.png"` | `rspack_image_tag "x.png"` |
| `favicon_pack_tag "x.svg"` | `rspack_favicon_tag "x.svg"` |

The `*_pack_path` and `*_pack_tag` helpers for assets take the path with the `images/` prefix, the `rspack_*` ones do not: they look in `app/javascript/images` themselves, so `rspack_asset_path "images/x.png"` looks for `app/javascript/images/images/x.png` and raises `MissingAsset`.

Webpacker resolved `import "../src/app"` to `app.scss` as well as `app.js`. Rspack does not. Add the extension to `resolve.extensions` in `rspack.config.mjs`, and a Sass loader if the app imports `.scss` from JavaScript ([Adding tools](guide.md#adding-tools)).

When nothing calls a pack helper any more, remove `config/webpacker.yml`, `config/webpack/`, and the `@rails/webpacker` or `shakapacker` packages and gems.

## Sass and Tailwind CSS

`rails new --css sass` and `--css tailwind` set up dartsass-rails and tailwindcss-rails, which `rspack:migrate` leaves alone: they build CSS into `app/assets/builds`, which Propshaft or Sprockets keep serving. To bundle the CSS with Rspack instead, add Sass or Tailwind to `rspack.config.mjs` and remove the gem ([Adding tools](guide.md#adding-tools); the Tailwind section lists what to remove).

## A new app with `rails new`

`template.rb` works with any `rails new` options. The default importmap setup is migrated to Rspack; add Sass, Tailwind, React or TypeScript afterwards ([Adding tools](guide.md#adding-tools)).
