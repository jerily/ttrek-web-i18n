# Mount a page catalog editor

## Hosted apps

Use one `ttrek-web-i18n` mount per project, together with `ttrek-web-user`. Use `i18n/maker` for all static page text, including single-language pages. Give the editor group the `i18n.edit` permission. A minimal `app.json` mount list follows.

```json
[
  {"package": "ttrek-web-user", "prefix": "/user"},
  {
    "package": "ttrek-web-i18n",
    "id": "copy",
    "prefix": "/i18n",
    "settings": {"i18n_locales": "en,fr,fr-CA", "master_template": "layout-page.html.jinja"}
  }
]
```

The mount prefix locates the editor and its assets. A template owner ships its catalogs under its own `i18n/`. The host imports the mounted packages' catalogs, then merges project `i18n/*.json` files with the same page name, entry key and locale. For example, an app can add a French `sign_in` translation in `i18n/user_account.json` while inheriting the rest of the account package’s labels. `i18n/maker` can appear on any host route. With the mount above, the edit link for `home` is `/i18n/_edit/home`.

| Mount setting | Default | Effect |
| --- | --- | --- |
| `i18n_locales` | Required | Comma-separated language tags in editor order. The first tag selects the default translation for every entry. For a single-language site, supply one tag. |
| `i18n_include_editor` | `true` | Load the Markdown editor. Set to `false` for standard textareas. |
| `i18n_allow_images` | `false` | Render Markdown images. In hosted apps, enable this with a directly nested `ttrek-web-files` mount, for example at `/i18n/files`. The form can then attach images and insert them in the text. |
| `master_template` | Application layout | A project template with a `body` block. Set `""` to select the package layout. |

The catalog form shows compact translation fields. Focusing formatted Markdown or choosing **Full editor** opens a dialog for that entry. Switching languages keeps edits in the form until **Publish catalog** applies them together. When the visual editor is disabled, the dialog edits Markdown source. A member can attach images from the bound library while publishing a catalog. File links resolve through the library's read policy.

## Native Tcl

```tcl
package require ttrek-web-i18n 0.2.0

::ttrek::web::i18n::initdb $db
set store [::ttrek::web::i18n::create -connection $db -domain example.test -title "Studio"]
set mountedPackages {ttrek-web-user ttrek-web-i18n}
::ttrek::web::i18n::sync $store [file join $projectRoot i18n] $mountedPackages

set options [dict create -store $store -config {i18n_locales en,fr,fr-CA} -widget-templates $projectTemplates]
set context [dict create prefix /i18n options $options dependencies [dict create ttrek-web-user $accounts]]
set mounted [::ttrek::web::i18n::mount $router $context]
set config [dict get $mounted service]
$registry register ttrek-web-i18n $config -connection $db -templates [dict get $mounted templates]
```

Use a `tpersist` connection with `-autobegin false` for explicit import and publish transactions. Keep the domain stable across project revisions and distinct across projects. List all mounted source packages when calling `sync`. Multiple instances of a package share its catalogs. The combined package and app sources determine which catalogs stay active. A missing app directory still imports package defaults. A validation or database error rolls back the import.

`-widget-templates` supplies the trusted Jinja sources for the maker and its includes. For a custom editor layout pass `master_template` (source text) and `templates` (its named dependencies) in `-config`. Native hosts can pass `-context` to supply typed layout fields per request and `-navigation` for label/URL pairs. Pass both `-authorize` and `-csrf` to enable editing. The same authorization callback controls edit links, form access and publishing. To enable the image picker, set `i18n_allow_images` and pass a prepared `-files` mount on the same connection. Use `[list ::ttrek::web::i18n::published_file $store $filesStore]` as its read authorization callback for attached images.

The standalone web host and hosted previews handle page editing for mounted catalogs. Include `{% include "i18n-edit.jinja" %}` in each master layout. The authorization callback receives `edit {}` for the layout control and the catalog name when a visitor inspects or edits a field. In a custom host, bind the page context before dispatch, pass its reserved layout fields to full pages with `core::page_layout`, and finish the authorized edit render before releasing its collector. Supply the preferences mount when the site declares a `locale` preference.

```tcl
set copyContext [::ttrek::web::i18n::request_context $config $request $prefsMount]
set context [::ttrek::web::i18n::page_context $config $request [dict merge $context $copyContext]]
try {
    set response [$router dispatch $request $context]
    if {[dict exists $context i18n_placements]} {
        set response [::ttrek::web::i18n::page_result [dict get $context i18n_placements] $response]
    }
} finally {
    if {[dict exists $context i18n_placements]} {[dict get $context i18n_placements] destroy}
}
```

For a native package view, merge the result of `package_fields` into the typed view model and include `core::widget_templates` in the renderer’s template dictionary. The catalog filename supplies the first part of each widget key. For example, a billing view using `i18n/payments_ui.json` can render its payment method label in a heading or a quoted attribute.

```tcl
set labels [::ttrek::web::i18n::package_fields ttrek-web-payments payments_ui $context]
set model [dict merge $model $labels]
set templates [dict merge $templates [::ttrek::web::core::widget_templates]]
```

```jinja
{% include "widgets.jinja" %}
<h2>{{ widget("payments_ui:payment_method") }}</h2>
```

Pass Markdown entry keys as the fourth argument to `package_fields` and place their rendered prose with `widget("catalog:prose:key")`. Package views can render bundled English before a catalog store is mounted.
