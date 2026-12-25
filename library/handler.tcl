namespace eval ::ttrek::web::i18n {}
source [file join [file dirname [info script]] keys.tcl]

# The host binds a single per-request service for the site's catalog directory.
proc ::ttrek::web::i18n::safe_interp_i18n {prefix member services operation args} {
    if {$operation ne "get_edit_url" || [llength $args] != 1} {
        throw {TTREK DATA 422} "Expected i18n get_edit_url page."
    }
    set page [lindex $args 0]
    if {![valid_key $page]} {throw {TTREK DATA 422} "Invalid page key."}
    tailcall {*}[dict get $services default] get_edit_url $page
}

proc ::ttrek::web::i18n::member_i18n {config request context writable operation page} {
    if {$operation ne "get_edit_url"} {throw {TTREK DATA 422} "Unknown i18n operation."}
    if {![authorized $config $request $context edit $page]} {return {}}
    try {
        load [dict get $config -store] $page
    } trap {WEB I18N 404} {} {return {}}
    return [dict get $config -prefix]/_edit/$page
}

proc ::ttrek::web::i18n::safe_interp_i18n_sample {prefix writable operation page} {return {}}

package provide ttrek-web-i18n::handler 1.0
