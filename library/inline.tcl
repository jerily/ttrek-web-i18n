# Called once for an HTML page request, before dispatch. Ordinary views receive
# the layout control and keep the original catalog reader.
proc ::ttrek::web::i18n::page_context {mount request context} {
    set inspect [expr {[::ttrek::web::core::header $request x-ttrek-i18n-edit] eq "placements"}]
    set path [dict get $request path]
    set prefix [dict get $mount -prefix]
    if {[dict get $request method] ne "GET" || [string match "$prefix/_*" $path] ||
        (![string equal $path /] && [file extension $path] in {.js .mjs .css .png .svg .webp .jpeg .jpg .woff .woff2}) ||
        ![authorized $mount $request $context edit {}]} {
        if {$inspect} {fail 403 "Page editing requires permission on the current preview."}
        return $context
    }
    set copy [labels ttrek-web-i18n i18n_ui $context]
    dict set context layout_fields i18n_edit [list M [dict create available {BOOL 1} active [list BOOL $inspect] \
        prefix [list S $prefix] edit [dict get $copy edit_this_page] done [dict get $copy done_editing]]]
    if {$inspect} {
        set placements [Placements new $mount $request $context $copy]
        dict set context i18n_placements $placements
        dict set context i18n_mount [$placements reader [dict get $context i18n_mount]]
    }
    return $context
}

proc ::ttrek::web::i18n::page_result {placements response} {
    if {[dict get $response statusCode] != 200} {return $response}
    if {![string match "text/html*" [dict getdef $response headers content-type {}]] ||
        [dict getdef $response isBase64Encoded false]} {
        return [::ttrek::web::core::response 422 "Expected a rendered page." text/plain]
    }
    dict set response body [$placements document [dict get $response body]]
    dict set response headers content-type {application/json; charset=utf-8}
    dict set response headers cache-control {private, no-store}
    return $response
}

# A private render requested by the page editor. The normal renderer and the
# widget() macro never allocate this object or consult a placement table.
oo::class create ::ttrek::web::i18n::Placements {
    variable store nonce catalogs references ids authorize copy
    constructor {mount request context strings} {
        package require twebserver
        set store [dict get $mount -store]
        set authorize [list ::ttrek::web::i18n::authorized $mount $request $context edit]
        set copy $strings
        set nonce [binary encode hex [::twebserver::random_bytes 12]]
        set catalogs {}
        set references {}
        set ids {}
    }

    method reader {config} {
        dict set config -placements [self]
        dict remove $config -store
    }

    method mark {page key target selected revision value {exact false} {fallback {}}} {
        set identity [list $page $key $target $selected $revision $exact $fallback]
        if {![dict exists $ids $identity]} {
            set id [dict size $ids]
            dict set ids $identity $id
            set field [dict create catalog [list S $page] key [list S $key] \
                locale [list S $target] displayed [list S $selected] revision [list N $revision]]
            if {$exact} {dict set field exact {BOOL true}}
            if {$fallback ne {}} {dict set field fallback [list M $fallback]}
            dict set references $id [list M $field]
        }
        set id [dict get $ids $identity]
        return [list S "\uE000$nonce.$id\uE001[lindex $value 1]\uE002$nonce.$id\uE003"]
    }

    method render {config props preference output} {
        set page [dict get $props page]
        if {![dict exists $catalogs $page]} {
            if {![{*}$authorize $page]} {
                dict set catalogs $page {}
            } else {
                try {
                    dict set catalogs $page [::ttrek::web::i18n::load $store $page]
                } trap {WEB I18N 404} {} {dict set catalogs $page {}}
            }
        }
        set item [dict get $catalogs $page]
        if {$item eq {}} {
            set normal [dict replace $config -store $store]
            return [::ttrek::web::i18n::maker $normal [dict replace $props locale [lindex $preference 0]] {} {} $output]
        }
        set entries [dict get $item entries]
        set revision [dict get $item revision]
        set target [lindex $preference 0]
        if {$output in {labels widgets}} {
            set data [::ttrek::web::i18n::maker_fields $config $props $entries $preference $output]
            if {$output eq "labels"} {return $data}
            set slots [lindex [dict get $data package_widgets] 1]
            set source [dict get $props source_locale]
            set bundled [::ttrek::web::i18n::bundled_copy [dict get $props package] $page $source]
            if {$source ni $preference} {lappend preference $source}
            foreach entry $entries {
                set key [dict get $entry key]
                set selected [::ttrek::web::i18n::selected_locale [dict get $entry translations] $preference]
                set fallback {}
                if {$selected eq {} && [dict exists $bundled $key]} {
                    set selected $source
                    set raw [dict get $bundled $key]
                    set fallback [dict create text $raw plain [list BOOL [::ttrek::web::i18n::plain_translation $config [lindex $raw 1]]]]
                } elseif {$selected eq $source && $source ni [dict get $config -locales]} {
                    set raw [dict get $entry translations $source]
                    set fallback [dict create text [list S $raw] plain [list BOOL [::ttrek::web::i18n::plain_translation $config $raw]]]
                }
                foreach name [list ${page}:$key ${page}:prose:$key] {
                    if {[dict exists $slots $name]} {
                        dict set slots $name [my mark $page $key $target $selected $revision [dict get $slots $name] false $fallback]
                    }
                }
            }
            dict set data package_widgets [list M $slots]
            return $data
        }
        set locales [dict get $config -locales]
        set name [dict getdef $props template {}]
        if {$name ne {}} {
            set default [lindex $locales 0]
            set slots {}
            foreach entry $entries {
                set key [dict get $entry key]
                set translations [dict get $entry translations]
                set selected [::ttrek::web::i18n::selected_locale $translations $preference]
                set current {S {}}
                foreach tag $locales {
                    set text [dict getdef $translations $tag {}]
                    set value [list S [::ttrek::web::i18n::render_markdown $config $text]]
                    set shown [expr {$text eq {} ? {} : $tag}]
                    dict set slots locale:${tag}:$key [my mark $page $key $tag $shown $revision $value true]
                    if {$tag eq $selected} {set current $value}
                }
                dict set slots default:$key [dict get $slots locale:${default}:$key]
                dict set slots $key [my mark $page $key $target $selected $revision $current]
            }
            set templates [dict merge [dict get $config -widget-templates] [::ttrek::web::core::widget_templates]]
            set html [::ttrek::web::i18n::render_template $templates $name [dict create package_widgets [list M $slots]]]
            return [dict create package_widgets [list M [dict create i18n:content [list S $html]]]]
        }
        set key [dict getdef $props label {}][dict getdef $props prose {}]
        set value {S {}}
        foreach entry $entries {
            if {[dict get $entry key] ne $key} continue
            set translations [dict get $entry translations]
            set selected [::ttrek::web::i18n::selected_locale $translations $preference]
            set text [dict getdef $translations $selected {}]
            if {[dict getdef $props prose {}] ne {}} {
                set html [::ttrek::web::i18n::render_markdown $config $text]
            } else {
                set html [::ttrek::web::i18n::escape_label $text]
            }
            set value [my mark $page $key $target $selected $revision [list S $html]]
            break
        }
        return [dict create package_widgets [list M [dict create i18n:content $value]]]
    }

    method document {html} {
        # Slots can be collected once and used conditionally, in attributes,
        # or inside nested widget templates. Only report emitted references.
        set used {}
        set pattern [format {\uE000%s\.([0-9]+)\uE001} $nonce]
        foreach {match id} [regexp -all -inline $pattern $html] {
            if {[dict exists $references $id]} {dict set used $id [dict get $references $id]}
        }
        ::ttrek::web::core::encode_json [list M [dict create html [list S $html] nonce [list S $nonce] fields [list M $used] copy [list M $copy]]]
    }
}

# Compare the rendered paragraphs with literal text so punctuation such as "2 * 3" stays
# editable inline. Formatting, entities and source-significant escapes open
# the Markdown editor and always round-trip through the stored source.
proc ::ttrek::web::i18n::plain_translation {config text} {
    set literal [string map [list & {&amp;} < {&lt;} > {&gt;} \" {&quot;}] $text]
    set prose [string map [list <p> {} </p> "\n"] [render_markdown $config $text]]
    expr {[regsub -all {\s+} [string trim $literal] { }] eq [regsub -all {\s+} [string trim $prose] { }]}
}

proc ::ttrek::web::i18n::edit_field {config request context item params saving} {
    set key [dict get $params key]
    set locale [dict get $params locale]
    set locales [dict get $config -locales]
    if {![valid_key $key] || $locale ni $locales} {fail 404 "Unknown catalog field"}
    set entries [dict get $item entries]
    set index [lsearch -exact [lmap entry $entries {dict get $entry key}] $key]
    if {$index < 0} {fail 404 "Unknown catalog field"}
    set entry [lindex $entries $index]
    if {$saving} {
        set fields [::ttrek::web::core::form $request 4194304]
        if {[lsort [dict keys $fields]] ne {csrf revision text}} {fail 400 "Expected a translation, revision and CSRF token"}
        set token [dict get $fields csrf]
        if {$token eq {} || ![{*}[dict get $config -csrf] verify $request $context $token]} {fail 403 "Invalid CSRF token"}
        set revision [dict get $fields revision]
        if {![string is entier -strict $revision] || $revision < 1} {fail 400 "Invalid revision"}
        if {$revision != [dict get $item revision]} {fail 409 "Catalog changed. Reload before publishing."}
        set value [markdown_value [dict get $fields text]]
        if {$value eq {}} {dict unset entry translations $locale} else {dict set entry translations $locale $value}
        lset entries $index $entry
        set item [save [dict get $config -store] [dict get $item page] $entries $revision]
    } else {
        set token [{*}[dict get $config -csrf] issue $request $context {}]
        if {$token eq {}} {error "CSRF callback returned an empty token"}
    }
    set translations [dict get $entry translations]
    set selected [selected_locale $translations [maker_locales $locales $locale]]
    set value [dict getdef $translations $selected {}]
    set fields [dict create text [list S $value] displayed [list S $selected] revision [list N [dict get $item revision]] \
        locales [list L [lmap tag $locales {list S $tag}]] csrf [list S $token] plain [list BOOL [plain_translation $config $value]] \
        rich [list BOOL [dict get $config -config i18n_include_editor]] \
        placeholders [list L [lmap token [dict get $entry placeholders] {list S $token}]]]
    if {[dict get $config -config i18n_include_editor]} {dict set fields markdown_bundle [markdown_bundle]}
    ::ttrek::web::core::response 200 [::ttrek::web::core::encode_json [list M $fields]] {application/json; charset=utf-8}
}
