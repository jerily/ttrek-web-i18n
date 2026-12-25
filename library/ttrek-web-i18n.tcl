package require ttrek-web-components 0.1.0
package require -exact ttrek-web-i18n::manifest 0.2.1
package require ttrek-web-i18n::handler 1.0
package require tpersist
package require cmark_gfm 0.1.2
package require jinja2
package require tjson

namespace eval ::ttrek::web::i18n {
    variable root [file dirname [file dirname [info script]]]
}
proc ::ttrek::web::i18n::fail {status message} {
    return -code error -errorcode [list WEB I18N $status] $message
}

source [file join $::ttrek::web::i18n::root library content.tcl]
source [file join $::ttrek::web::i18n::root library templates.tcl]
source [file join $::ttrek::web::i18n::root library inline.tcl]
source [file join $::ttrek::web::i18n::root library http.tcl]
source [file join $::ttrek::web::i18n::root library mount.tcl]
package provide ttrek-web-i18n 0.2.1
