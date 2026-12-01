proc ::ttrek::web::i18n::mount {router args} {
    set config [::ttrek::web::core::options {
        -store {} -prefix /i18n -authorize {} -csrf {} -files {}
        -widget-templates {} -context {} -layout-context {} -navigation {} -config {}
    } {*}$args]
    set settings [::ttrek::web::core::options {
        master_template {} templates {} i18n_include_editor true i18n_allow_images false i18n_locales {}
    } {*}[dict get $config -config]]
    foreach option {i18n_include_editor i18n_allow_images} {
        set value [dict get $settings $option]
        if {![string is boolean -strict $value]} {error "$option must be a boolean"}
        dict set settings $option [expr {!!$value}]
    }
    if {[string trim [dict get $settings i18n_locales]] eq {}} {error "i18n_locales requires at least one language tag"}
    set locales {}
    foreach value [split [dict get $settings i18n_locales] ,] {
        set locale [locale_tag [string trim $value]]
        if {$locale in $locales} {error "Duplicate locale: $locale"}
        lappend locales $locale
    }
    dict set config -locales $locales
    dict set config -config $settings
    set store [dict get $config -store]
    if {![dict exists $store kind] || [dict get $store kind] ne "i18n"} {error "Expected an i18n store"}
    set prefix [::ttrek::web::core::normalize_prefix [dict get $config -prefix] false]
    dict set config -prefix $prefix
    if {([dict get $config -authorize] eq {}) != ([dict get $config -csrf] eq {})} {
        error "Editing requires both -authorize and -csrf"
    }
    if {[dict get $config -files] ne {}} {
        package require ttrek-web-files
        if {[dict get $config -files -store -connection] ne [dict get $store -connection]} {
            error "Page catalogs and attachments must share a database connection"
        }
    }
    set templates [page_templates $config]
    dict for {name source} $templates {
        ::jinja2::validate $source -templates $templates -path $name
    }
    set manifest [::ttrek::web::core::manifest ttrek-web-i18n]
    ::ttrek::web::core::install $router [::ttrek::web::core::route_plan $manifest $prefix $config $settings]
    return $config
}
