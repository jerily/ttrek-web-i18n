proc ::ttrek::web::i18n::mount {router context} {
    set options [::ttrek::web::core::mount_options $context]
    if {![dict exists $options -store] && [dict exists $context platform contentStore]} {
        dict set options -store [{*}[dict get $context platform contentStore] [dict get $context project] [dict get $context provider]]
    }
    if {[dict exists $context dependencies ttrek-web-user]} {
        set auth [dict get $context dependencies ttrek-web-user]
        if {[dict exists $context platform current]} {
            dict set options -authorize [list ::ttrek::web::i18n::authorize_edit [dict get $context platform current] [dict get $context app metadata] $auth]
        } elseif {![dict exists $options -authorize]} {
            dict set options -authorize [list ::ttrek::web::user::authorize_permission $auth i18n.edit]
        }
        if {![dict exists $options -csrf]} {dict set options -csrf [list ::ttrek::web::user::csrf $auth]}
    }
    if {[dict exists $context app manifest templates]} {
        dict set options -widget-templates [dict get $context app manifest templates]
    }
    set config [::ttrek::web::core::options {
        -store {} -prefix /i18n -authorize {} -csrf {} -files {}
        -widget-templates {} -context {} -layout-context {} -navigation {} -config {}
    } {*}$options]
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
    ::ttrek::web::core::install_component_routes $router
    ::ttrek::web::core::install $router [::ttrek::web::core::route_plan $manifest $prefix $config $settings]
    return [dict create service $config connection [dict get $store -connection] templates $templates \
        member [dict create prefix $prefix request_service [list ::ttrek::web::i18n::member_i18n $config]]]
}

proc ::ttrek::web::i18n::authorize_edit {current metadata auth request context action page} {
    expr {[::ttrek::web::user::authorize_permission $auth i18n.edit $request $context $action $page] &&
        [{*}$current $metadata]}
}

proc ::ttrek::web::i18n::file_policy {openStore project provider auth files} {
    set content [{*}$openStore $project $provider]
    return [list ::ttrek::web::i18n::published_file $content $files]
}

proc ::ttrek::web::i18n::provision {openStore app project provider} {
    set store [{*}$openStore $project $provider]
    return [list ::ttrek::web::i18n::sync $store [file join [dict get $app root] i18n] [dict keys [dict get $app manifest mounts]]]
}

proc ::ttrek::web::i18n::prepare_page {service mounts request context} {
    set prefs [dict getdef $mounts ttrek-web-prefs service {}]
    set context [dict merge $context [::ttrek::web::i18n::request_context $service $request $prefs]]
    if {[dict getdef $request headers cookie {}] ne {} || [dict exists $request headers x-ttrek-i18n-edit]} {
        try {
            set context [::ttrek::web::i18n::page_context $service $request $context]
        } trap {WEB I18N 403} {message} {
            return [dict create response [::ttrek::web::core::response 403 $message {text/plain; charset=utf-8}]]
        }
    }
    set result [dict create context $context]
    if {[dict exists $context i18n_placements]} {
        set placements [dict get $context i18n_placements]
        dict set result finish [list ::ttrek::web::i18n::page_result $placements]
        dict set result release [list $placements destroy]
    }
    return $result
}

proc ::ttrek::web::i18n::write_page {currentWrite metadata router request context} {
    {*}$currentWrite $metadata $router $request $context
}
