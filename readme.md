# ttrek-web-i18n

Render editable, localized Markdown inside the site's own Jinja layouts. A project or package ships page catalogs in its own `i18n/` directory. Apps can override individual package translations by supplying the same filename, key and locale. The filename gives the page its permanent key. A site with `i18n/home.json` can render its homepage with the following selection.

```tcl
set layout [widget collect {i18n/maker {page home template intro.jinja} intro}]
set fields [dict create edit_url [list S [i18n get_edit_url home]]]
return [render home.jinja $fields -widgets $layout]
```

For plain labels and quoted HTML attributes, select an entry directly, for example `{i18n/maker {page cart label checkout} checkout}`. The widget escapes the selected text. Select `prose` to render one Markdown entry with its formatting, or use a maker template to lay out several entries.

The host page includes `widgets.jinja` and places `{{ widget("intro") }}` where the introduction belongs. In `templates/intro.jinja`, include `widgets.jinja` and use `{{ widget("headline") }}` to insert the HTML fragment produced by the Markdown renderer.

## Install

With the private ttrek registry configured, install `ttrek-web-i18n@0.2.0` using `ttrek install`. For a local checkout, put the package directory on `TCLLIBPATH`, or build and install into a prefix with CMake. The shared `ttrek-web-components` package supplies the prebuilt `markdown-editor` module and CSS. The catalog and inline page editor import the module when they need a rich editor.

## Write a page catalog

```json
{
  "entries": [
    {
      "key": "headline",
      "translations": {"en": "## Studio portfolio", "fr-CA": "## Portfolio du studio"}
    },
    {
      "key": "date_format",
      "translations": {"en": "%Y-%m-%d", "fr": "%d/%m/%Y"},
      "placeholders": ["%Y", "%m", "%d"]
    }
  ]
}
```

Place UTF-8 JSON files directly under `i18n/`. Page and entry keys start with a lowercase ASCII letter and use lowercase letters, digits, or single underscores between words. The maximum key length is 100 characters. Each file can contain up to one MiB of JSON. Entry keys must be unique within the page. The array order is the order in the editor.

Every entry requires a `translations` object mapping language tags to Markdown strings. List the default language first in `i18n_locales`. For the example above, `en,fr,fr-CA` makes English the default. Supported tags consist of a language, an optional script and an optional region, such as `fr`, `fr-CA`, and `zh-Hant-TW`. The package canonicalizes their casing. Empty translation fields fall back when rendered. Optional `placeholders` names literal tokens local to this entry.

## Edit and publish

Open the page's edit link as a member with `i18n.edit`. Each entry displays one editor per configured locale. Publish the entire catalog in one operation. When another editor or an import changes the same catalog first, reload before reapplying your edits. The Markdown editor supports emphasis, headings, lists, links and GFM tables. Use the Markdown source view for constructs outside the visual editor. The site template's CSS controls how rendered elements appear.

The visual editor highlights declared placeholders in browsers supporting CSS Custom Highlight. The form also lists the tokens beside the entry. Translators can move or omit them. Both the stored Markdown and rendered text retain the literal tokens, including clock directives. Formatting a date belongs to the application that consumes the format.

## Source and live data

Importing records a source baseline for each catalog. An unchanged import preserves browser edits. If a deployment changes one entry's French translation, only that value takes the new source text. Other live values survive. Package entries keep their order and the app can append entries. Removing a source entry removes it from the live catalog. Removing a source translation clears that translation. Removing a catalog deactivates the page. Reintroducing the same file restores its retained edits when its source values still match the baseline.

Browser publication writes to the package database. To obtain portable JSON for a page's current published values, native code can serialize its ordered entries.

```tcl
set page [::ttrek::web::i18n::load $store home]
set json [::ttrek::web::i18n::catalog_json [dict get $page entries]]
```

The resulting document imports into a fresh store and can serve as the source for a later project revision. See the [mount guide](MOUNTING.md) and [widget and command reference](docs/ttrek-web-i18n.md).

## Browser assets

The `cdn.files` list in [app.json](app.json) registers the browser files under `assets/`. The host supplies the package URLs in `ttrek_cdn`. Standalone templates retain the original local routes. Register new imports and stylesheets with their sibling files and release a new package version when the bytes change.
