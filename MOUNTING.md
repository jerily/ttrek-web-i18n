# Mount a page catalog editor

## Hosted apps

Use one `ttrek-web-i18n` mount per project, together with the account mount. Give the editor group the `i18n.edit` permission. A minimal `app.json` mount list follows.

```json
[
  {"package": "ttrek-web-user", "prefix": "/user"},
  {
    "package": "ttrek-web-i18n",
    "id": "copy",
    "prefix": "/i18n",
    "settings": {"i18n_locales": "en,fr,fr-CA", "i18n_master_template": "page.html.jinja"}
  }
]
```

The mount prefix locates the editor and its assets. The source directory is always `i18n/` at the project root. `i18n/maker` can appear on any host route. With the mount above, the edit link for `home` is `/i18n/_edit/home`.

| Mount setting | Default | Effect |
| --- | --- | --- |
| `i18n_locales` | Required | Comma-separated language tags in editor order. The first tag selects the default translation for every entry. For a single-language site, supply one tag. |
| `i18n_include_editor` | `true` | Load the Markdown editor. Set to `false` for standard textareas. |
| `i18n_allow_images` | `false` | Render Markdown images. In hosted apps, enable this with a directly nested `ttrek-web-files` mount, for example at `/i18n/files`. The form can then attach images and insert them in the text. |
| `i18n_master_template` | Empty string | A trusted project template for the edit form. Include a `body` block. |

A custom editor layout should load `{{ assets }}/editor.css` and the deferred `{{ assets }}/markdown-editor.bundle.js` when `editing` is true. The packaged layout already does this. A member can attach images from the bound library while publishing a catalog. File links resolve through the library's read policy.

## Native Tcl

```tcl
package require ttrek-web-i18n 0.1.1

::ttrek::web::i18n::initdb $db
set store [::ttrek::web::i18n::create -connection $db -domain example.test -title "Studio"]
::ttrek::web::i18n::sync $store [file join $projectRoot i18n]

set config [::ttrek::web::i18n::mount $router -store $store -prefix /i18n \
    -config {i18n_locales en,fr,fr-CA} -widget-templates $projectTemplates \
    -authorize [list ::ttrek::web::user::authorize_permission $accounts i18n.edit] \
    -csrf [list ::ttrek::web::user::csrf $accounts]]
$registry register ttrek-web-i18n $config -connection $db \
    -templates [::ttrek::web::i18n::page_templates $config]
```

Use a `tpersist` connection with `-autobegin false` for explicit import and publish transactions. Keep the domain stable across project revisions and distinct across projects. Schema initialization and source import are explicit operations. Importing an absent or empty catalog directory deactivates this domain's catalog inventory. A validation or database error rolls back the import.

`-widget-templates` supplies the trusted Jinja sources for the maker and its includes. For a custom editor layout pass `master_template` (source text) and `templates` (its named dependencies) in `-config`. Native hosts can pass `-context` to supply typed layout fields per request and `-navigation` for label/URL pairs. Pass both `-authorize` and `-csrf` to enable editing. The same authorization callback controls edit links, form access and publishing. To enable the image picker, set `i18n_allow_images` and pass a prepared `-files` mount on the same connection. Use `[list ::ttrek::web::i18n::published_file $store $filesStore]` as its read authorization callback for attached images.
