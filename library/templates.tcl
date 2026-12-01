proc ::ttrek::web::i18n::page_templates {{config {}}} {
    variable root
    variable templates
    if {![info exists templates]} {
        set templates {}
        foreach path [glob -directory [file join $root templates] *.html.jinja] {
            dict set templates [file tail $path] [::ttrek::web::core::read_text $path]
        }
    }
    if {$config eq {}} {return $templates}
    set settings [dict get $config -config]
    set available [dict merge $templates [dict get $settings templates]]
    if {[dict get $settings master_template] ne {}} {
        dict set available page.html.jinja [dict get $settings master_template]
    }
    return $available
}

proc ::ttrek::web::i18n::render_template {templates name context} {
    ::jinja2::render [dict get $templates $name] [::tjson::typed_to_json [list M $context]] \
        -templates $templates -path $name
}

proc ::ttrek::web::i18n::maker {config properties request context} {
    set templates [dict get $config -widget-templates]
    set name [dict get $properties template]
    if {![dict exists $templates $name]} {error "Unknown i18n/maker template: $name"}
    try {
        set catalog [load [dict get $config -store] [dict get $properties page]]
    } trap {WEB I18N 404} {} {return {html {S {}}}}

    set locales [dict get $config -locales]
    set preference {}
    if {[dict exists $properties locale] && [dict get $properties locale] ne {}} {
        set tag [locale_tag [dict get $properties locale]]
        # Try the exact translation first, then the configured base language.
        foreach candidate [list $tag [lindex [split $tag -] 0]] {
            if {$candidate in $locales && $candidate ni $preference} {lappend preference $candidate}
        }
    }
    set images [expr {[dict get $config -config i18n_allow_images] ? "on" : "off"}]
    set defaults {}
    set selected {}
    set localized {}
    foreach locale $locales {dict set localized $locale {}}
    foreach entry [dict get $catalog entries] {
        set key [dict get $entry key]
        set fallback [list S [::cmark_gfm::render_gfm_html [dict get $entry default] -images $images]]
        dict set defaults $key $fallback
        foreach locale $locales {
            set html {}
            if {[dict exists $entry translations $locale]} {
                set html [::cmark_gfm::render_gfm_html [dict get $entry translations $locale] -images $images]
            }
            dict set localized $locale $key [list S $html]
        }
        set resolved $fallback
        foreach locale $preference {
            if {[dict exists $entry translations $locale] && [dict get $entry translations $locale] ne {}} {
                set resolved [dict get $localized $locale $key]
                break
            }
        }
        dict set selected $key $resolved
    }
    dict for {locale entries} $localized {dict set localized $locale [list M $entries]}
    set fields [dict create widget_data [list M $selected] widget_default [list M $defaults] widget_locales [list M $localized]]
    dict create html [list S [render_template $templates $name $fields]]
}
