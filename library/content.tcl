# The imported catalog is the baseline for merging later project revisions.
# The separate live catalog holds browser edits and their revision number.
namespace eval ::ttrek::web::i18n {namespace import ::tpersist::db_*}

proc ::ttrek::web::i18n::initdb {connection} {
    variable root
    db_apply_schema $connection [file join $root sql schema.json] -additive true
}

proc ::ttrek::web::i18n::create {args} {
    set store [::ttrek::web::core::options {-connection {} -domain default -title I18n} {*}$args]
    if {[dict get $store -connection] eq {}} {error "-connection is required"}
    set domain [dict get $store -domain]
    if {![regexp {^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$} $domain]} {error "invalid domain"}
    dict set store -domain [string tolower $domain]
    dict set store kind i18n
    return $store
}

# Support a language, optional script, and optional alphabetic or numeric region.
proc ::ttrek::web::i18n::locale_tag {tag} {
    if {![regexp {^([a-zA-Z]{2,8})(?:-([a-zA-Z]{4}))?(?:-([a-zA-Z]{2}|[0-9]{3}))?$} $tag -> language script region]} {
        fail 400 "invalid language tag: $tag"
    }
    if {[string equal -nocase $language default]} {fail 400 "reserved language tag: $tag"}
    set parts [list [string tolower $language]]
    if {$script ne {}} {lappend parts [string totitle $script]}
    if {$region ne {}} {lappend parts [string toupper $region]}
    return [join $parts -]
}

proc ::ttrek::web::i18n::markdown_value {value} {
    if {[string first \x00 $value] >= 0} {fail 400 "Markdown contains NUL"}
    return [string map [list "\r\n" "\n" "\r" "\n"] $value]
}

# Convert the ordered, typed JSON to the editor's entry list. Only translations
# are keyed by user-supplied locale names and canonical spellings must be unique.
proc ::ttrek::web::i18n::catalog_entries {json} {
    set location {catalog root}
    try {
        set catalog [::tjson::json_to_typed -maxbytes 1048576 -maxdepth 8 $json]
        set fields [::ttrek::web::core::fields $catalog {entries L}]
        set keys {}
        set entries {}
        foreach node [lindex [dict get $fields entries] 1] {
            set location [format {entries[%d]} [llength $entries]]
            set fields [::ttrek::web::core::fields $node {key S translations M} {placeholders L}]
            set key [lindex [dict get $fields key] 1]
            if {![valid_key $key]} {error "invalid entry key: $key"}
            if {[dict exists $keys $key]} {error "duplicate entry key: $key"}
            dict set keys $key 1
            set translations {}
            dict for {name translation} [lindex [dict getdef $fields translations {M {}}] 1] {
                set tag [locale_tag $name]
                if {[lindex $translation 0] ne "S" || [dict exists $translations $tag]} {
                    error "invalid or duplicate translation for $key: $tag"
                }
                dict set translations $tag [markdown_value [lindex $translation 1]]
            }
            set placeholders {}
            if {[dict exists $fields placeholders]} {
                foreach token [lindex [dict get $fields placeholders] 1] {
                    lassign $token type value
                    if {$type ne "S" || $value eq {} || [regexp {[[:cntrl:]]} $value] || $value in $placeholders} {
                        error "invalid or duplicate placeholder for $key"
                    }
                    lappend placeholders $value
                }
            }
            lappend entries [dict create key $key translations $translations placeholders $placeholders]
        }
    } on error {message} {
        if {[string match {*manifest*} $message]} {
            set message [string map {{manifest field} field {manifest object} object} $message]
            append message {. Expected catalog format: {"entries":[{"key":"heading","translations":{"en":"Hello"}}]}.}
        }
        fail 400 "invalid catalog at $location: $message"
    }
    return $entries
}

# Canonical portable JSON. Entries retain their source order. The order of
# properties in translation objects is insignificant when comparing baselines.
proc ::ttrek::web::i18n::catalog_json {entries} {
    set nodes {}
    foreach entry $entries {
        set translations {}
        foreach tag [lsort -ascii [dict keys [dict get $entry translations]]] {
            dict set translations $tag [list S [markdown_value [dict get $entry translations $tag]]]
        }
        set fields [dict create key [list S [dict get $entry key]] translations [list M $translations]]
        if {[dict exists $entry placeholders] && [llength [dict get $entry placeholders]]} {
            dict set fields placeholders [list L [lmap token [dict get $entry placeholders] {list S $token}]]
        }
        lappend nodes [list M $fields]
    }
    set json [::ttrek::web::core::encode_json [list M [dict create entries [list L $nodes]]]]
    if {[string length [encoding convertto utf-8 $json]] > 1048576} {fail 413 "catalog exceeds one MiB"}
    return $json
}

proc ::ttrek::web::i18n::scope {store statement {page {}}} {
    set statement [db_where $statement [db_eq [db_col domain] [db_value [dict get $store -domain]]]]
    if {$page ne {}} {set statement [db_where $statement [db_eq [db_col page] [db_value $page]]]}
    return $statement
}

proc ::ttrek::web::i18n::load {store page} {
    if {![valid_key $page]} {fail 400 "invalid catalog key"}
    set query [scope $store [db_select web_i18n_catalogs -columns {revision live_catalog}] $page]
    set query [db_where $query -expr {active = TRUE}]
    set rows [dict get [db_execute [dict get $store -connection] $query] rows]
    if {![llength $rows]} {fail 404 "catalog not found"}
    set row [lindex $rows 0]
    return [dict create page $page revision [dict get $row revision] entries [catalog_entries [dict get $row live_catalog]]]
}

# Acquire the domain's write lock before reading any rows, including for an
# empty domain. This serializes snapshot imports with other imports and browser
# saves, and avoids upgrading stale SQLite read transactions to writers.
proc ::ttrek::web::i18n::lock_domain {store} {
    set db [dict get $store -connection]
    try {
        db_increment $db web_i18n_domains [dict create domain [dict get $store -domain]] serial
    } on error {message options} {
        # The Tcl SQLite driver reports a busy writer as a plain error when
        # the caller's busy timeout expires.
        if {[db_dialect $db] eq "sqlite" && $message in {{database is locked} {database table is locked}}} {
            fail 409 "another catalog write is in progress; retry"
        }
        return -options $options $message
    }
}

proc ::ttrek::web::i18n::update_catalog {store page revision changes} {
    dict set changes revision [expr {$revision + 1}]
    set update [scope $store [db_values [db_update web_i18n_catalogs] $changes] $page]
    set update [db_where $update [db_eq [db_col revision] [db_value $revision]]]
    if {[dict get [db_execute [dict get $store -connection] $update] rowcount] != 1} {
        fail 409 "catalog changed; reload before saving"
    }
}

# Check the submitted shape even for native callers. Entry identity, order and
# placeholder declarations are managed by the project catalog.
proc ::ttrek::web::i18n::save {store page entries expectedRevision} {
    if {![string is entier -strict $expectedRevision] || $expectedRevision < 1} {fail 400 "invalid revision"}
    set json [catalog_json $entries]
    set entries [catalog_entries $json]
    db_transaction [dict get $store -connection] {
        lock_domain $store
        set item [load $store $page]
        if {[dict get $item revision] != $expectedRevision} {fail 409 "catalog changed; reload before saving"}
        set previous [dict get $item entries]
        if {[llength $entries] != [llength $previous]} {fail 400 "catalog entry count changed"}
        foreach entry $entries old $previous {
            if {[dict get $entry key] ne [dict get $old key] || [dict get $entry placeholders] ne [dict get $old placeholders]} {
                fail 400 "catalog entry key, order or placeholders changed"
            }
        }
        set json [catalog_json $entries]
        if {$json ne [catalog_json $previous]} {
            update_catalog $store $page $expectedRevision [dict create live_catalog $json]
            dict set item entries $entries
            dict incr item revision
        }
    }
    return $item
}

proc ::ttrek::web::i18n::read_catalogs {directory} {
    set catalogs {}
    try {
        set type [file type $directory]
    } trap {POSIX ENOENT} {} {return $catalogs}
    # Native Unix directories need traverse permission. Tcl zipfs directories
    # are traversable even though they do not report an executable mode.
    if {$type ne "directory" || ![file readable $directory] ||
        ($::tcl_platform(platform) eq "unix" && [file system $directory] eq "native" && ![file executable $directory])} {
        fail 400 "catalog source must be a readable directory"
    }
    foreach path [lsort -ascii [glob -nocomplain -directory $directory -- *]] {
        set page [file rootname [file tail $path]]
        if {[file type $path] ne "file" || [file extension $path] ne ".json" || ![valid_key $page]} {
            fail 400 "expected a regular <page_key>.json catalog: [file tail $path]"
        }
        set channel [open $path rb]
        try {set bytes [read $channel 1048577]} finally {close $channel}
        if {[string length $bytes] > 1048576} {fail 413 "catalog exceeds one MiB: $page"}
        if {[catch {encoding convertfrom utf-8 $bytes} text] || [encoding convertto utf-8 $text] ne $bytes} {
            fail 400 "invalid UTF-8 in $page.json"
        }
        try {
            set entries [catalog_entries $text]
            dict set catalogs $page [catalog_json $entries]
        } trap {WEB I18N} {message options} {
            return -options $options "$page.json: $message"
        }
    }
    return $catalogs
}

# The latest source owns the entry list and metadata. Replace a value only when
# that translation changed upstream since the last import.
proc ::ttrek::web::i18n::merge_entries {baseline live incoming} {
    set oldEntries {}
    foreach entry $baseline {dict set oldEntries [dict get $entry key] $entry}
    set liveEntries {}
    foreach entry $live {dict set liveEntries [dict get $entry key] $entry}
    set merged {}
    foreach entry $incoming {
        set key [dict get $entry key]
        if {[dict exists $oldEntries $key]} {
            set old [dict get $oldEntries $key]
            set current [dict get $liveEntries $key]
            set translations [dict get $current translations]
            set previous [dict get $old translations]
            set next [dict get $entry translations]
            foreach tag [dict keys $previous] {
                if {![dict exists $next $tag]} {dict unset translations $tag}
            }
            dict for {tag text} $next {
                if {![dict exists $previous $tag] || $text ne [dict get $previous $tag]} {dict set translations $tag $text}
            }
            dict set entry translations $translations
        }
        lappend merged $entry
    }
    return $merged
}

# Package catalog keys are stable across app revisions. Overlay only the
# translations supplied by the app so an override can be a single label.
proc ::ttrek::web::i18n::overlay_entries {defaults overrides} {
    set entries {}
    foreach entry $defaults {dict set entries [dict get $entry key] $entry}
    foreach entry $overrides {
        set key [dict get $entry key]
        if {[dict exists $entries $key]} {
            dict set entry translations [dict merge [dict get $entries $key translations] [dict get $entry translations]]
            if {![llength [dict get $entry placeholders]]} {
                dict set entry placeholders [dict get $entries $key placeholders]
            }
        }
        dict set entries $key $entry
    }
    return [dict values $entries]
}

# Import only the packages mounted by this app. Repeated instances share
# their package's source. Two packages must use distinct page keys.
proc ::ttrek::web::i18n::source_catalogs {directory packages} {
    set catalogs {}
    set names [lmap provider $packages {lindex [split $provider @] 0}]
    foreach package [lsort -unique $names] {
        set root [::ttrek::web::core::directory $package]
        dict for {page json} [read_catalogs [file join $root i18n]] {
            if {[dict exists $catalogs $page]} {error "Duplicate package catalog: $page"}
            dict set catalogs $page $json
        }
    }
    dict for {page json} [read_catalogs $directory] {
        if {[dict exists $catalogs $page]} {
            set defaults [catalog_entries [dict get $catalogs $page]]
            set json [catalog_json [overlay_entries $defaults [catalog_entries $json]]]
        }
        dict set catalogs $page $json
    }
    return $catalogs
}

proc ::ttrek::web::i18n::sync {store directory {packages {}}} {
    set catalogs [source_catalogs $directory $packages]
    set db [dict get $store -connection]
    db_transaction $db {
        lock_domain $store
        set rows [dict get [db_execute $db [scope $store [db_select web_i18n_catalogs]]] rows]
        foreach row $rows {
            set page [dict get $row page]
            set revision [dict get $row revision]
            if {![dict exists $catalogs $page]} {
                if {[dict get $row active]} {update_catalog $store $page $revision {active 0}}
                continue
            }
            set source [dict get $catalogs $page]
            dict unset catalogs $page
            set baseline [dict get $row source_catalog]
            if {$source eq $baseline && [dict get $row active]} {continue}
            set live [merge_entries [catalog_entries $baseline] [catalog_entries [dict get $row live_catalog]] [catalog_entries $source]]
            update_catalog $store $page $revision [dict create source_catalog $source live_catalog [catalog_json $live] active 1]
        }
        dict for {page source} $catalogs {
            set values [dict create domain [dict get $store -domain] page $page source_catalog $source live_catalog $source revision 1 active 1]
            try {
                db_execute $db [db_values [db_insert web_i18n_catalogs] $values]
            } trap {TDBC CONSTRAINT_VIOLATION} {} {
                fail 409 "catalog appeared during import; retry"
            }
        }
    }
}
