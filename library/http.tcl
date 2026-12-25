proc ::ttrek::web::i18n::authorized {config request context action page} {
    set callback [dict get $config -authorize]
    expr {$callback ne {} && [{*}$callback $request $context $action $page]}
}

proc ::ttrek::web::i18n::dispatch {config action request context params} {
    try {
        if {$action eq "asset"} {
            variable root
            set name [dict get $params asset]
            set types {style.css text/css page-toggle.css text/css page-toggle.js text/javascript page-editor.js text/javascript page-editor.css text/css field-editor.js text/javascript catalog-editor.js text/javascript catalog.css text/css}
            if {![dict exists $types $name]} {fail 404 "Unknown editor asset"}
            set body [::ttrek::web::core::read_text [file join $root assets $name]]
            return [::ttrek::web::core::response 200 $body "[dict get $types $name]; charset=utf-8"]
        }
        set page [dict get $params page]
        if {![valid_key $page]} {fail 404 "Unknown catalog"}
        set saving [expr {[dict get $request method] eq "POST"}]
        if {![authorized $config $request $context [expr {$saving && $action ne "format" ? "save" : "edit"}] $page]} {
            fail 403 "Catalog editing requires permission"
        }
        set store [dict get $config -store]
        set item [load $store $page]
        if {$action eq "format"} {
            set fields [::ttrek::web::core::form $request 4194304]
            set token [dict getdef $fields csrf {}]
            if {$token eq {} || ![{*}[dict get $config -csrf] verify $request $context $token]} {fail 403 "Invalid CSRF token"}
            if {![dict exists $fields text]} {fail 400 "Expected a translation"}
            set plain [plain_translation $config [dict get $fields text]]
            return [::ttrek::web::core::response 200 [::ttrek::web::core::encode_json [list BOOL $plain]] {application/json; charset=utf-8}]
        }
        if {$action eq "field"} {return [edit_field $config $request $context $item $params $saving]}
        if {$saving} {return [publish $config $request $context $item]}
        return [editor $config $request $context $item]
    } trap {WEB} {message options} {
        return [::ttrek::web::core::response [lindex [dict get $options -errorcode] 2] "[::ttrek::web::i18n::error_text ttrek-web-i18n $context $message $options]\n" {text/plain; charset=utf-8}]
    }
}

proc ::ttrek::web::i18n::editor {config request context item} {
    set page [dict get $item page]
    set token [{*}[dict get $config -csrf] issue $request $context {}]
    if {$token eq {}} {error "CSRF callback returned an empty token"}
    set editing [dict get $config -config i18n_include_editor]
    set prefix [dict get $config -prefix]
    set rows {}
    foreach entry [dict get $item entries] {
        set key [dict get $entry key]
        set tokens [list L [lmap tokenText [dict get $entry placeholders] {list S $tokenText}]]
        set fields {}
        foreach locale [dict get $config -locales] {
            set text [dict getdef $entry translations $locale {}]
            set plain [plain_translation $config $text]
            lappend fields [list M [dict create plain [list BOOL $plain] name [list S $locale.$key] label [list S $locale] markdown [list S $text]]]
        }
        lappend rows [list M [dict create key [list S $key] placeholders $tokens \
            tokens_json [list S [::ttrek::web::core::encode_json $tokens]] fields [list L $fields]]]
    }
    set links {}
    foreach link [dict get $config -navigation] {
        lassign $link label href
        lappend links [list M [dict create label [list S $label] href [list S $href]]]
    }
    set copyContext [dict merge [dict create i18n_mount $config] $context]
    set copyFields [package_fields ttrek-web-i18n i18n_ui $copyContext]
    set title [lindex [dict get [labels ttrek-web-i18n i18n_ui $copyContext] edit_page] 1]
    set fields [dict create {*}$copyFields page [list S $page] title [list S [string map [list %page% $page] $title]] csrf [list S $token] revision [list N [dict get $item revision]] \
        prefix [list S $prefix] assets [list S $prefix/_assets] edit_url [list S $prefix/_edit/$page] entries [list L $rows] \
        home {S /} brand [list S [dict get $config -store -title]] navigation [list L $links] editing [list BOOL $editing]]
    if {$editing} {
        dict set fields markdown_bundle [list S [::ttrek::web::core::encode_json [markdown_bundle]]]
    }
    if {[dict get $config -context] ne {}} {
        set fields [dict merge [{*}[dict get $config -context] $request $context] $fields]
    }
    if {[dict get $config -config i18n_allow_images] && [dict get $config -files] ne {}} {
        set files [dict get $config -files]
        dict set fields attachment_picker [list S [::ttrek::web::files::picker_html $files \
            {mode both visibility public multiple true name attachment accept image/*} $request $context]]
        if {$editing} {
            dict set fields image_picker [list S [::ttrek::web::files::image_picker_html $files {editor true visibility public} $request $context]]
        }
        set attachments {}
        foreach file [::ttrek::web::files::attachments [dict get $files -store] $page] {
            set id [dict get $file id]
            lappend attachments [list M [dict create id [list S $id] name [list S [dict get $file filename]] \
                mime [list S [dict get $file mime]] url [list S "[dict get $files -prefix]/read/$id"]]]
        }
        dict set fields attachments [list L $attachments]
    }
    foreach key {image_picker attachment_picker} {
        if {[dict exists $fields $key]} {
            ::ttrek::web::core::place_widget fields $key [lindex [dict get $fields $key] 1]
            dict unset fields $key
        }
    }
    set fields [::ttrek::web::core::layout_fields $fields [dict getdef $config -layout-context {}] $request $context]
    ::ttrek::web::core::response 200 [render_template [page_templates $config] edit.html.jinja $fields]
}

proc ::ttrek::web::i18n::publish {config request context item} {
    set fields [::ttrek::web::core::form $request 4194304]
    if {![dict exists $fields csrf] || [dict get $fields csrf] eq {} ||
        ![{*}[dict get $config -csrf] verify $request $context [dict get $fields csrf]]} {fail 403 "Invalid CSRF token"}
    if {![dict exists $fields revision]} {fail 400 "Missing revision"}
    set revision [dict get $fields revision]
    if {![regexp {^[1-9][0-9]*$} $revision]} {fail 400 "Invalid revision"}
    if {$revision ne [dict get $item revision]} {fail 409 "Catalog changed. Reload before publishing."}
    set fields [dict remove $fields csrf revision]
    set entries {}
    foreach entry [dict get $item entries] {
        set key [dict get $entry key]
        foreach locale [dict get $config -locales] {
            set name $locale.$key
            if {![dict exists $fields $name]} {fail 400 "Missing catalog field: $name"}
            set text [dict get $fields $name]
            if {$text ne {}} {
                dict set entry translations $locale $text
            } else {
                dict unset entry translations $locale
            }
            dict unset fields $name
        }
        lappend entries $entry
    }
    set files [dict get $config -files]
    set attach {}
    set remove {}
    if {$files ne {} && [dict get $config -config i18n_allow_images]} {
        if {[dict exists $fields attachment]} {set attach [split [dict get $fields attachment] ,]}
        if {[dict exists $fields remove_attachment]} {set remove [dict get $fields remove_attachment]}
        if {[llength $attach] > 16} {fail 400 "Select at most 16 new attachments"}
        foreach id [concat $attach [list $remove]] {
            if {$id ne {} && ![regexp {^file_[0-9A-Za-z]{27}$} $id]} {fail 400 "Invalid attachment ID"}
        }
        if {$remove ne {} && $remove in $attach} {fail 400 "Cannot attach and remove the same image"}
        set fields [dict remove $fields attachment remove_attachment]
    }
    if {[dict size $fields]} {fail 400 "Unexpected catalog fields"}
    set store [dict get $config -store]
    set page [dict get $item page]
    db_transaction [dict get $store -connection] {
        set saved [save $store $page $entries $revision]
        # An attachment-only publish also invalidates previously opened forms.
        if {([llength $attach] || $remove ne {}) && [dict get $saved revision] == $revision} {
            update_catalog $store $page $revision {}
        }
        foreach id $attach {
            ::ttrek::web::files::attach_selected $files $request $context $id $page
            set file [::ttrek::web::files::record [dict get $files -store] $id]
            if {![::ttrek::web::files::resizable [dict get $file mime]]} {
                fail 400 "Choose a PNG, JPEG, GIF, or WebP image"
            }
        }
        if {$remove ne {}} {::ttrek::web::files::detach [dict get $files -store] $remove $page}
    }
    set response [::ttrek::web::core::response 303 {}]
    dict set response headers location [dict get $config -prefix]/_edit/$page
    return $response
}

proc ::ttrek::web::i18n::published_file {store files file request context} {
    foreach page [::ttrek::web::files::targets $files [dict get $file id]] {
        if {![valid_key $page]} continue
        try {
            load $store $page
            return 1
        } trap {WEB I18N 404} {} {continue}
    }
    return 0
}
