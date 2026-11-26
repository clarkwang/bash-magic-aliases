#!/bin/bash
# vi:set ts=8 sw=4 et:
#
# Author: Clark Wang <dearvoid at gmail.com>

# _uplevel [-u "var1 var2 ..."] "cmd .." [args ..]
function _uplevel()
{
    if [[ $1 == '-u' ]]; then
        unset -v -- $2 || return
        shift 2
    fi

    eval "shift; $1"
}

#
# by Gemini 4 Neon
#
function _quote()
{
    local vname str ret

    if [[ $# == 2 ]]; then
        vname="$1"
        str="$2"
    else
        return 2
    fi

    if [[ -z $str ]]; then
        ret="''"
    else
        printf -v ret '%q' "$str"
        if [[ $ret == "\$'"* ]]; then
            # Avoid Bash 3.2 interactive history expansion after \' inside $'...'
            ret=${ret//!/\\041}
        elif [[ $ret != "$str" || $str == *'~'* ]]; then
            local safe_pat='[-+=%@:,./[:word:]]'
            local dq_esc='[\\"`$]'
            local INF=999999999
            local u='' s='' d=''
            local lu=0 ls=$INF ld=$INF
            local base lbase nu ns nd lnu lns lnd
            local i len=${#str} ch d_ch d_cost

            for ((i = 0; i < len; ++i)); do
                ch=${str:i:1}

                # Best closed prefix before ch (Unquoted state)
                base=$u lbase=$lu
                if (( ls + 1 < lbase )); then
                    base="${s}'" lbase=$(( ls + 1 ))
                fi
                if (( ld + 1 < lbase )); then
                    base="${d}\"" lbase=$(( ld + 1 ))
                fi

                # State U: emit ch unquoted
                if [[ $ch == $safe_pat ]]; then
                    nu="${base}${ch}" lnu=$(( lbase + 1 ))
                elif (( i == len - 1 )) && [[ $ch == ' ' ]]; then
                    # We don't want the final result to end with <space> which
                    # is not copy-n-paste friendly.
                    nu='' lnu=$INF
                else
                    nu="${base}\\${ch}" lnu=$(( lbase + 2 ))
                fi

                # State S: inside '...' (still open)
                if [[ $ch == \' ]]; then
                    ns='' lns=$INF
                elif (( ls <= lbase + 1 )); then
                    ns="${s}${ch}" lns=$(( ls + 1 ))
                else
                    ns="${base}'${ch}" lns=$(( lbase + 2 ))
                fi

                # State D: inside "..." (still open; '!' forbidden for histexpand)
                if [[ $ch == '!' ]]; then
                    nd='' lnd=$INF
                else
                    if [[ $ch == $dq_esc ]]; then
                        d_ch="\\${ch}" d_cost=2
                    else
                        d_ch=$ch d_cost=1
                    fi
                    if (( ld <= lbase + 1 )); then
                        nd="${d}${d_ch}" lnd=$(( ld + d_cost ))
                    else
                        nd="${base}\"${d_ch}" lnd=$(( lbase + 1 + d_cost ))
                    fi
                fi

                u=$nu lu=$lnu
                s=$ns ls=$lns
                d=$nd ld=$lnd
            done

            # Best closed result (break ties in favor of single quotes over unquoted)
            ret=$u lbase=$lu
            if (( ls + 1 <= lbase )); then
                ret="${s}'" lbase=$(( ls + 1 ))
            fi
            if (( ld + 1 < lbase )); then
                ret="${d}\"" lbase=$(( ld + 1 ))
            fi
        fi
    fi

    local "$1" && _uplevel -u "$1" "$1="'"$1"' "$ret"
}

function _magic_quote()
{
    local -a locals=( locals \
                      major minor bash44 \
                      no_run use_declare use_printf use_Q verbose \
                      arr cmd opt pat sep iter \
                      i s )
    ###=1=###
    local ${locals[@]}

    use_printf=0 use_declare=0 use_Q=0 no_run=0 verbose=0
    bash44=0
    sep='``'
    arr=()

    major=${BASH_VERSINFO[0]}
    minor=${BASH_VERSINFO[1]}
    if (( (major == 4 && minor >= 4) || major > 4 )); then
        bash44=1
    fi

    cmd=$( history 1 )
    if [[ $cmd == *$'\n'* ]]; then
        printf '!!! does not support multi-lined command\n' >&2
        return 1
    fi

    pat='^ *[0-9]+ +([^ ]+)( +([^ ]|[^ ].*[^ ]))? *$'
    #               (1    )(2 (3              ))
    if [[ $cmd =~ $pat ]]; then
        if [[ ${BASH_REMATCH[1]} != mquote ]]; then
            printf '!!! mquote must be the first word in the command\n' >&2
            return 1
        fi
        cmd=${BASH_REMATCH[3]}
    else
        printf '!!! invalid history entry: %s\n' "$cmd" >&2
        return 1
    fi

    pat='^ *-([dnpQv]+) *(.*)$'
    #                  ^^__ Here cannot use " +" or "mquote -v" would not work.
    while [[ $cmd =~ $pat ]]; do
        opt=${BASH_REMATCH[1]}
        cmd=${BASH_REMATCH[2]}
        [[ $opt == *d* ]] && use_declare=1
        [[ $opt == *n* ]] && no_run=1
        [[ $opt == *p* ]] && use_printf=1
        [[ $opt == *Q* ]] && use_Q=1
        [[ $opt == *v* ]] && verbose=1
    done

    if (( ! bash44 )); then
        use_Q=0
    fi

    if [[ $cmd != *"$sep"* ]]; then
        no_run=1
        cmd="$sep$cmd$sep"
    fi

    for ((i = 0; ; ++i)); do
        s=${cmd%%"$sep"*}
        arr[i]=$s

        if [[ $cmd != *"$sep"* ]]; then
            break
        else
            cmd=${cmd#*"$sep"}
        fi
    done
    if (( ${#arr[@]} % 2 != 1 )); then
        printf '!!! %s\n' "$sep .. $sep does not match" >&2
        return 1
    fi

    cmd=''
    pat='^[{]([0-9]+)[}](.*)$'
    #        (1     )   (2 )
    for ((i = 0; i < ${#arr[@]}; ++i)); do
        s=${arr[i]}
        if (( i % 2 == 1 )); then
            if [[ $s =~ $pat ]]; then
                iter=${BASH_REMATCH[1]}
                s=${BASH_REMATCH[2]}
            else
                iter=1
            fi
            if (( iter > 9 )); then
                printf "!!! %s\n" "n must be < 10 for $sep{n}..$sep" >&2
                return 1
            fi
            for (( ; iter; --iter)); do
                if (( use_printf )); then
                    #s=$( printf '%q' "$s" )
                    printf -v s '%q' "$s"
                elif (( use_Q )); then
                    s=${s@Q}
                elif (( use_declare )); then
                    s=$( declare -p s )
                    s=${s#*=}
                else
                    # use my own quoting
                    _quote s "$s"
                fi
            done
        fi
        cmd="$cmd$s"
    done

    if (( verbose || no_run )); then
        printf '>>> %s\n' "$cmd" >&2
    fi
    if (( ! no_run )); then
        _uplevel -u "${locals[*]}" "$cmd"
    fi
}

alias mquote='_magic_quote #'
