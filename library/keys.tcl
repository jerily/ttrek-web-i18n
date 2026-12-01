proc ::ttrek::web::i18n::valid_key {key} {
    expr {[string length $key] <= 100 && [regexp {^[a-z][a-z0-9]*(_[a-z0-9]+)*$} $key]}
}
