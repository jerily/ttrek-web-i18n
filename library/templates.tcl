proc ::ttrek::web::i18n::page_templates {{config {}}} {
    variable root
    variable templates
    if {![info exists templates]} {
        set templates [::ttrek::web::core::widget_templates]
        foreach path [glob -directory [file join $root templates] *.html.jinja] {
            dict set templates [file tail $path] [::ttrek::web::core::read_text $path]
        }
    }
    if {$config eq {}} {return $templates}
    set settings [dict get $config -config]
    set available [dict merge $templates [dict get $settings templates]]
    if {[dict get $settings master_template] ne {}} {
        dict set available layout-page.html.jinja [dict get $settings master_template]
    }
    return $available
}

# The inline editor and catalog import the same module when a rich field opens.
proc ::ttrek::web::i18n::markdown_bundle {} {
    set bundle [::ttrek::web::components::resolve markdown-editor]
    list M [dict create module [list S [dict get $bundle module]] \
        css [list L [lmap url [dict get $bundle css] {list S $url}]]]
}

proc ::ttrek::web::i18n::render_template {templates name context} {
    ::jinja2::render [dict get $templates $name] [::tjson::typed_to_json [list M [::ttrek::web::core::browser_fields $context]]] \
        -templates $templates -path $name
}

# Bind the read side of the catalog mount after all companion routes exist.
# A caller with no locale preference uses the first configured language.
proc ::ttrek::web::i18n::request_context {mount request {prefs {}}} {
    set locales [dict get $mount -locales]
    set locale {}
    if {[dict exists $prefs -definitions locale]} {
        set visitor [::ttrek::web::prefs::begin $prefs $request]
        try {
            set choice [$visitor preference get locale]
            if {$choice in $locales} {set locale $choice}
        } finally {$visitor destroy}
    }
    set config [dict create i18n_allow_images [dict get $mount -config i18n_allow_images]]
    dict create i18n_mount [dict create -store [dict get $mount -store] -locales $locales -config $config] i18n_locale $locale
}

# Shared entry point for package pages, widgets and restricted route renderers.
proc ::ttrek::web::i18n::package_fields {package page context {proseKeys {}} {output widgets}} {
    if {![dict exists $context i18n_mount]} {set context {}}
    set mount [dict getdef $context i18n_mount {-locales en}]
    maker $mount [dict create package $package page $page source_locale en prose_keys $proseKeys] {} $context $output
}

# Non-HTML outputs such as mail subjects and HTTP diagnostics need plain text.
proc ::ttrek::web::i18n::labels {package page context} {
    set fields [package_fields $package $page $context {} labels]
    lindex [dict get $fields copy] 1
}

# Service APIs return diagnostics in English. At the display boundary resolve
# only messages the owning package declares, preserving external provider text.
proc ::ttrek::web::i18n::display_message {package context message} {
    variable messageKeys
    set page [string map {- _} [string range $package 10 end]]_messages
    if {![info exists messageKeys($package)]} {
        set keys {}
        dict for {key field} [bundled_copy $package $page en] {
            dict set keys [lindex $field 1] $key
        }
        set messageKeys($package) $keys
    }
    if {![dict exists $messageKeys($package) $message]} {return $message}
    set fields [package_fields $package $page $context {} labels]
    lindex [dict get [lindex [dict get $fields copy] 1] [dict get $messageKeys($package) $message]] 1
}

proc ::ttrek::web::i18n::error_text {package context message options} {
    if {[dict exists $options -account-message]} {
        return [::ttrek::web::user::message_copy $context {*}[dict get $options -account-message]]
    }
    set code [dict get $options -errorcode]
    switch -- [lrange $code 0 1] {
        {TTREK DATA} {
            if {[lindex $code 3] eq "ttrek-web-adapters"} {set package ttrek-web-adapters}
        }
        {WEB CORE} {set package ttrek-web-core}
        {WEB FILES} {set package ttrek-web-files}
        {WEB PAYMENTS} {set package ttrek-web-payments}
    }
    display_message $package $context $message
}

# Resolve a regional preference once, then choose a value for each entry.
proc ::ttrek::web::i18n::maker_locales {locales locale} {
    set preference {}
    if {$locale ne {}} {
        set tag [locale_tag $locale]
        foreach candidate [list $tag [lindex [split $tag -] 0]] {
            if {$candidate in $locales && $candidate ni $preference} {lappend preference $candidate}
        }
    }
    set default [lindex $locales 0]
    if {$default ni $preference} {lappend preference $default}
    return $preference
}

proc ::ttrek::web::i18n::selected_locale {translations preference} {
    foreach tag $preference {
        if {[dict getdef $translations $tag {}] ne {}} {return $tag}
    }
    return {}
}

# Read the template owner's source when a native mount has no store or a
# published entry has no translation in any configured language.
proc ::ttrek::web::i18n::bundled_copy {package page sourceLocale} {
    variable bundledCatalogs
    if {![valid_key $page]} {error "Invalid package catalog name: $page"}
    set id [list $package $page $sourceLocale]
    if {![info exists bundledCatalogs($id)]} {
        set root [::ttrek::web::core::directory $package]
        set json [::ttrek::web::core::read_text [file join $root i18n $page.json]]
        set fields {}
        foreach entry [catalog_entries $json] {
            set value [dict getdef $entry translations $sourceLocale {}]
            dict set fields [dict get $entry key] [list S $value]
        }
        set bundledCatalogs($id) $fields
    }
    return $bundledCatalogs($id)
}

# Native forms need escaped strings for labels and attributes, plus Markdown
# HTML for the prose fields that the template places in a block.
proc ::ttrek::web::i18n::escape_label {value} {
    string map [list & {&amp;} < {&lt;} > {&gt;} \" {&quot;} ' {&#39;}] $value
}

proc ::ttrek::web::i18n::render_markdown {config markdown} {
    set images [expr {[dict getdef $config -config i18n_allow_images false] ? "on" : "off"}]
    ::cmark_gfm::render_gfm_html $markdown -images $images
}

proc ::ttrek::web::i18n::maker_fields {config properties entries preference output} {
    set sourceLocale [dict get $properties source_locale]
    set copy [bundled_copy [dict get $properties package] [dict get $properties page] $sourceLocale]
    set locale [lindex $preference 0]
    if {$sourceLocale ni $preference} {lappend preference $sourceLocale}
    foreach entry $entries {
        set translations [dict get $entry translations]
        set tag [selected_locale $translations $preference]
        if {$tag ne {}} {dict set copy [dict get $entry key] [list S [dict get $translations $tag]]}
    }
    if {$output eq "labels"} {return [dict create copy [list M $copy] locale [list S $locale]]}
    set page [dict get $properties page]
    set slots {}
    dict for {key field} $copy {
        dict set slots ${page}:$key [list S [escape_label [lindex $field 1]]]
    }
    foreach key [dict getdef $properties prose_keys {}] {
        dict set slots ${page}:prose:$key [list S [render_markdown $config [lindex [dict get $copy $key] 1]]]
    }
    dict create package_widgets [list M $slots] locale [list S $locale]
}

# Each placement on a GET can share the published catalog in the host's request scope.
proc ::ttrek::web::i18n::published_entries {store page} {
    set cacheKey [list i18n_entries $store $page]
    set cache [llength [info commands ::ttrek::web::user::request_get]]
    if {$cache && [::ttrek::web::user::request_get $cacheKey entries]} {return $entries}
    try {
        set entries [dict get [load $store $page] entries]
    } trap {WEB I18N 404} {} {set entries {}}
    if {$cache} {::ttrek::web::user::request_put $cacheKey $entries}
    return $entries
}

proc ::ttrek::web::i18n::maker {config properties request context {output fragment}} {
    set page [dict get $properties page]
    set locales [dict get $config -locales]
    set locale [dict getdef $properties locale {}]
    if {$locale eq {}} {set locale [dict getdef $context i18n_locale {}]}
    set preference [maker_locales $locales $locale]
    set entries {}
    if {[dict exists $config -store]} {
        set entries [published_entries [dict get $config -store] $page]
    } elseif {[dict exists $config -placements]} {
        return [[dict get $config -placements] render $config $properties $preference $output]
    }
    if {$output in {labels widgets}} {
        return [maker_fields $config $properties $entries $preference $output]
    }
    if {$output ne "fragment"} {error "Unknown maker output: $output"}
    set label [dict getdef $properties label {}]
    set prose [dict getdef $properties prose {}]
    set name [dict getdef $properties template {}]
    if {($label ne {}) + ($prose ne {}) + ($name ne {}) != 1} {
        error "Select one i18n/maker label, prose entry or template"
    }
    if {$name eq {}} {
        set key $label$prose
        if {![valid_key $key]} {error "Invalid i18n/maker entry: $key"}
        set html {}
        foreach entry $entries {
            if {[dict get $entry key] ne $key} continue
            set translations [dict get $entry translations]
            set tag [selected_locale $translations $preference]
            if {$tag eq {}} break
            set value [dict get $translations $tag]
            if {$prose ne {}} {
                set html [render_markdown $config $value]
            } else {
                set html [escape_label $value]
            }
            break
        }
        return [dict create package_widgets [list M [dict create i18n:content [list S $html]]]]
    }
    set templates [dict get $config -widget-templates]
    if {![dict exists $templates $name]} {error "Unknown i18n/maker template: $name"}
    if {![llength $entries]} {return {}}
    set defaultLocale [lindex $locales 0]
    set slots {}
    foreach entry $entries {
        set key [dict get $entry key]
        set translations [dict get $entry translations]
        foreach locale $locales {
            set html {}
            if {[dict exists $translations $locale]} {
                set html [render_markdown $config [dict get $translations $locale]]
            }
            dict set slots locale:${locale}:$key [list S $html]
        }
        set tag [selected_locale $translations $preference]
        if {$tag eq {}} {set tag $defaultLocale}
        dict set slots default:$key [dict get $slots locale:${defaultLocale}:$key]
        dict set slots $key [dict get $slots locale:${tag}:$key]
    }
    set templates [dict merge $templates [::ttrek::web::core::widget_templates]]
    set html [render_template $templates $name [dict create package_widgets [list M $slots]]]
    dict create package_widgets [list M [dict create i18n:content [list S $html]]]
}
