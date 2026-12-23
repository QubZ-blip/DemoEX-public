#!/usr/bin/env bash
# Модуль 2. Автоматическая настройка ВМ на хосте Proxmox VE.
# Запуск от root: bash <имя этого файла> [--color | --no-color]
# Настраиваемые параметры указаны в начале файла.
set -euo pipefail
umask 077
declare -A NAME=([br_rtr]="BR-RTR-lin" [br_fw]="BR-FW-lin" [br_srv]="BR-SRV" [hq_rtr]="HQ-RTR-lin" [isp]="ISP" [hq_cli]="HQ-CLI" [hq_srv]="HQ-SRV" )
declare -A ID=([br_rtr]="20003" [br_fw]="20004" [br_srv]="20007" [hq_rtr]="20002" [isp]="20001" [hq_cli]="20006" [hq_srv]="20005" )
declare -A ADDRESS=([br_rtr]="172.16.3.1" [br_srv]="172.16.3.6" [hq_rtr]="192.168.100.1" [isp]="172.16.1.1" [hq_cli]="192.168.200.2" [hq_srv]="192.168.100.2" )
declare -A MASK=([br_rtr]="30" [br_srv]="30" [hq_rtr]="27" [isp]="28" [hq_cli]="28" [hq_srv]="27" )
declare -A GATEWAY=([br_rtr]="172.16.2.1" [br_srv]="172.16.3.5" [hq_rtr]="172.16.1.1" [isp]="10.207.192.1" [hq_cli]="192.168.200.1" [hq_srv]="192.168.100.1" )
declare -A DNS=([br_rtr]="192.168.100.2" [br_srv]="127.0.0.1" [hq_rtr]="192.168.100.2" [isp]="10.207.207.252" [hq_cli]="192.168.100.2" [hq_srv]="192.168.100.2" )
declare -A WAN_IF=([br_rtr]="ens20" [hq_rtr]="ens20" )
declare -A WAN_IP=([br_rtr]="172.16.2.2" [hq_rtr]="172.16.1.2" )
declare -a ROLES=([0]="isp" [1]="hq_rtr" [2]="br_rtr" [3]="hq_srv" [4]="br_srv" [5]="hq_cli")
declare -A SSH_PORT=([br_rtr]="22" [br_srv]="2027" [hq_rtr]="22" [hq_cli]="22" [hq_srv]="2027" )
declare -- AD_DNS="172.16.3.6"
declare -- AD_DOMAIN="au-team.irpo"
declare -- AD_GROUP="hq"
declare -- AD_PREFIX="hquser"
declare -- AD_HOST="hq-cli"
declare -- AD_WORKGROUP="AU-TEAM"
declare -- AD_ADMIN="Administrator"
declare -- AD_FORWARDER=""
declare -- DISK_ONE=""
declare -- DISK_TWO=""
declare -- HQ_ISO="/dev/sr0"
declare -- BR_ISO="/dev/sr0"
declare -- ISO_COMPOSE="compose.yaml"
declare -- ISO_SITE="docker/site_latest.tar"
declare -- ISO_DB="docker/mariadb_latest.tar"
declare -- ISO_PHP="web/index.php"
declare -- ISO_LOGO="web/logo.png"
declare -- ISO_SQL="web/dump.sql"
declare -- NFS_NET="192.168.200.0/28"
declare -- HQ_WEB_PORT="80"
declare -- BR_WEB_PORT="8080"
declare -- WAN_WEB_PORT="8080"
declare -- WAN_SSH_PORT="2027"
declare -A NTPS=([br_rtr]="172.16.2.1" [br_srv]="172.16.2.1" [hq_cli]="172.16.1.1" [hq_srv]="172.16.1.1" )
declare -- CLI_IF="ens19"
declare -- AD_RENEW="да"
declare -- NTP_UPSTREAM="ntp.ix.ru"
declare -- NTP_ALLOW="0.0.0.0/0"
declare -A SSH_USER=([br_rtr]="net_admin" [br_srv]="sshuser" [hq_rtr]="net_admin" [hq_cli]="user" [hq_srv]="sshuser" )
declare -- HQ_WEB_NAME="web.au-team.irpo"
declare -- HQ_HTTP_TEXT=""
declare -- BR_HTTP_TEXT=""
declare -- NFS_USER="user"
declare -- AD_ADMIN_PASSWORD="P@ssw0rd"
declare -- AD_USER_PASSWORD="P@ssw0rd"
declare -A SSH_PASSWORD=([br_rtr]="P@ssw0rd" [br_srv]="P@ssw0rd" [hq_rtr]="P@ssw0rd" [hq_cli]="resu" [hq_srv]="P@ssw0rd" )
declare -- DB_PASSWORD="P@ssw0rd"
declare -a GUEST_VARS=(
    NAME ID ADDRESS MASK GATEWAY DNS WAN_IF
    WAN_IP ROLES SSH_PORT AD_DNS AD_DOMAIN AD_GROUP AD_PREFIX
    AD_HOST AD_WORKGROUP AD_ADMIN AD_FORWARDER DISK_ONE DISK_TWO HQ_ISO
    BR_ISO ISO_COMPOSE ISO_SITE ISO_DB ISO_PHP ISO_LOGO ISO_SQL
    NFS_NET HQ_WEB_PORT BR_WEB_PORT WAN_WEB_PORT WAN_SSH_PORT NTPS CLI_IF
    AD_RENEW NTP_UPSTREAM NTP_ALLOW SSH_USER HQ_WEB_NAME HQ_HTTP_TEXT BR_HTTP_TEXT
    NFS_USER
)
declare -a GUEST_HELPERS=(
    g_fail g_free g_iso g_raid_disk_size g_raid_disk_empty
    g_raid_disks g_network g_wan g_firewall_backend g_dc_query
    g_dc_check_domain g_dc_state g_dc_new_parameters g_installed g_cached
    g_packages apt_large_rpm apt_alt_retry g_install_packages g_browser_source
    g_write g_ad_members g_ad_dns_check g_ad_dns_config g_ad_identity
    g_sudo_policy g_sudo_check g_chrony_verify g_dc_provision g_dc_start
    g_dc_dns g_ad_expiry g_raid_partition g_raid_mounted g_fstab
    g_nfs_policy g_compose_port g_apachectl g_db_state g_http
    g_logo
)
h_init () 
{ 
    (( EUID == 0 )) || { 
        printf '%s\n' 'Запустите скрипт от root на хосте PVE.' 1>&2;
        return 1
    };
    command -v qm > /dev/null || { 
        printf '%s\n' 'На хосте отсутствует qm.' 1>&2;
        return 1
    };
    perl -MJSON::PP -e 1 || { 
        printf '%s\n' 'На хосте требуется Perl с JSON::PP.' 1>&2;
        return 1
    };
    export LC_ALL=C
}
h_decode () 
{ 
    local expected=$1;
    perl -MJSON::PP -MEncode -Mutf8 -e '
        use strict;
        binmode STDOUT, ":encoding(UTF-8)";
        binmode STDERR, ":encoding(UTF-8)";
        my $want = shift;
        local $/;
        my $raw = <STDIN>;
        my $r = eval { JSON::PP->new->utf8->decode($raw // "") };
        die "Некорректный ответ qm guest exec\n" unless ref($r) eq "HASH";
        sub guest_text {
            my $s=shift // ""; my $bytes=$s;
            if ($s =~ /[^\x00-\x7f]/ && utf8::downgrade($bytes,1)) {
                my $decoded=eval { Encode::decode("UTF-8",$bytes,Encode::FB_CROAK) };
                return $decoded unless $@;
            }
            return $s;
        }
        print STDOUT guest_text($r->{"out-data"});
        print STDERR guest_text($r->{"err-data"});
        die "Вывод команды обрезан QGA\n" if $r->{"out-truncated"} || $r->{"err-truncated"};
        if (!$r->{exited}) {
            my $pid = $r->{pid} // "?";
            die "QGA не подтвердил завершение, PID $pid. Проверьте qm guest exec-status перед повтором.\n";
        }
        die "Гостевая команда прервана сигналом $r->{signal}\n" if $r->{signal};
        die "QGA не вернул exitcode\n" unless defined $r->{exitcode};
        if ($r->{exitcode} != $want) {
            print STDERR "Код гостевой команды: $r->{exitcode}, ожидался $want.\n";
            exit 1;
        }
    ' "$expected"
}
h_guest () 
{ 
    local role=$1 action=$2 result;
    shift 2;
    if ! result=$({ printf '%s\n' 'set -Eeuo pipefail' 'umask 077' 'export LC_ALL=C'
printf '%s\n' "trap 'printf \"Строка гостевого сценария %s, код %s\\n\" \"\$LINENO\" \"\$?\" >&2' ERR"
if [[ $action != g_probe ]]; then
    declare -p "${GUEST_VARS[@]}"
declare -f "${GUEST_HELPERS[@]}";
fi
case $action in 
    g_ad_dc)
        declare -p AD_USER_PASSWORD AD_ADMIN_PASSWORD
    ;;
    g_ad_password)
        declare -p AD_ADMIN_PASSWORD
    ;;
    g_ad_client)
        declare -p AD_ADMIN_PASSWORD
    ;;
    g_apache)
        declare -p DB_PASSWORD
    ;;
    g_ansible)
        declare -p SSH_PASSWORD
    ;;
esac
declare -f "$action"
printf '%s' "$action"
printf ' %q' "$role" "$@"
printf ' </dev/null\n'; } | qm guest exec "${ID[$role]}" --pass-stdin 1 --timeout 1800 -- /bin/bash -s); then
        printf '[%s, VMID %s] Ошибка запуска qm guest exec.\n' "${NAME[$role]}" "${ID[$role]}" 1>&2;
        return 1;
    fi;
    local expected=0;
    [[ $action != g_probe ]] || expected=37;
    if ! h_decode "$expected" <<< "$result"; then
        printf '[%s, VMID %s] Сбой гостевой команды.\n' "${NAME[$role]}" "${ID[$role]}" 1>&2;
        return 1;
    fi
}
h_console () 
{ 
    local mode=auto option line shade title;
    for option in "$@";
    do
        case $option in 
            --color | --no-color)
                mode=$option
            ;;
            *)
                printf 'Запуск: bash %s [--color | --no-color]\n' "${0##*/}" 1>&2;
                return 2
            ;;
        esac;
    done;
    if [[ $mode == auto && -t 1 && -z ${NO_COLOR+x} ]]; then
        mode=--color;
    fi;
    if [[ $mode == --color ]]; then
        local -a child=(--no-color);
        local package_section=0;
        local status_pattern='^  ([^ ]+) · ([0-9]+\. )?(.+) \.\.\. (ГОТОВО|ОШИБКА|ПРОПУЩЕНО)(.*)$';
        bash "$0" "${child[@]}" 2>&1 | while IFS= read -r line || [[ -n $line ]]; do
            if [[ $line == '── '* && $line != *' · VMID '* ]]; then
                package_section=0;
                if [[ $line == '── Установка пакетов ──' ]]; then
                    package_section=1;
                fi;
            fi;
            if (( package_section )); then
                package_print_line "$line";
                continue;
            fi;
            if [[ $line =~ $status_pattern ]]; then
                case ${BASH_REMATCH[4]} in 
                    ГОТОВО)
                        shade=92
                    ;;
                    ОШИБКА)
                        shade=91
                    ;;
                    ПРОПУЩЕНО)
                        shade='38;5;215'
                    ;;
                esac;
                printf '  \033[1;36m%-12s\033[0m  \033[38;5;111m%s\033[0m  \033[1;%sm%s\033[0m\033[38;5;186m%s\033[0m\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}" "$shade" "${BASH_REMATCH[4]}" "${BASH_REMATCH[5]}";
                continue;
            fi;
            case $line in 
                '')
                    printf '\n';
                    continue
                ;;
                '── '*' · VMID '*' ──' | '  '*' · VMID '*)
                    shade='1;36'
                ;;
                '── '*)
                    shade='1;33'
                ;;
                *' ... ГОТОВО' | '    Установлен:'* | '    Загрузка APT: пакеты и зависимости'*)
                    shade=92
                ;;
                *' ... ОШИБКА' | 'Настройка заблокирована.'* | '    Ошибка пакета:'*)
                    shade=91
                ;;
                *' ... ПРОПУЩЕНО.'* | 'Настройка выполнена частично.'*)
                    shade='38;5;186'
                ;;
                '    '*)
                    shade='38;5;186'
                ;;
                '[ВРУЧНУЮ]'*)
                    shade='38;5;186'
                ;;
                *)
                    shade='38;5;110'
                ;;
            esac;
            printf '\033[%sm%s\033[0m\n' "$shade" "$line";
        done;
        return;
    fi;
    title='Настройка и встроенные проверки';
    printf '\n── %s ──\n' "$title";
    h_configure < /dev/null
}
h_report () 
{ 
    local point=$1 role=$2 hint=$3 output;
    shift 3;
    printf '  %s · %s ... ' "${NAME[$role]}" "$point";
    if output=$("$@" 2>&1); then
        echo 'ГОТОВО';
        awk '/^Пароль .* был просрочен и обновлён|^Диски RAID: / && !seen[$0]++ {print "    "$0}' <<< "$output";
    else
        printf 'ОШИБКА\n';
        sed -n 's/^Причина: /    /p' <<< "$output";
        if [[ $output != *'Причина: '* && $output == *'Строка гостевого сценария '* ]]; then
            sed -n '/^Строка гостевого сценария /s/^/    /p' <<< "$output";
        fi;
        printf '    %s\n' "$hint";
        return 1;
    fi
}
h_check () 
{ 
    if ! h_report "$@"; then
        failures=$((failures+1));
    fi
}
h_probe () 
{ 
    local role=$1 state configuration actual;
    configuration=$(qm config "${ID[$role]}") || return 1;
    actual=$(awk '$1=="name:" {print $2}' <<< "$configuration");
    if [[ -n $actual && ${actual,,} != "${NAME[$role],,}" ]]; then
        printf 'VMID %s: имя в PVE %s, ожидалось %s.\n' "${ID[$role]}" "$actual" "${NAME[$role]}" 1>&2;
        return 1;
    fi;
    state=$(qm status "${ID[$role]}") || return 1;
    [[ $state == 'status: running' ]] || { 
        printf 'VMID %s: %s\n' "${ID[$role]}" "$state" 1>&2;
        return 1
    };
    qm guest cmd "${ID[$role]}" ping || return 1;
    h_guest "$role" g_probe
}
h_preflight () 
{ 
    local role failures=0;
    local -a available=() probes=("${ROLES[@]}");
    h_init;
    if [[ -n ${ID[br_fw]:-} ]]; then
        probes+=(br_fw);
    fi;
    printf '\n── Связь с ВМ ──\n';
    for role in "${probes[@]}";
    do
        if h_report 'Доступ к ВМ' "$role" 'Проверьте VMID, запуск ВМ и QEMU Guest Agent' h_probe "$role"; then
            if [[ $role != br_fw ]]; then
                available+=("$role");
            fi;
        else
            failures=$((failures+1));
        fi;
    done;
    printf '\n── Сеть, SSH, диски и ISO ──\n';
    for role in "${available[@]}";
    do
        case $role in 
            hq_srv | br_srv)
                h_check "SSH на порту ${SSH_PORT[$role]}" "$role" 'ss -lntp; systemctl status sshd; sshd -T' h_guest "$role" g_preflight_ssh
            ;;
        esac;
        h_check 'Готовность ВМ' "$role" 'ip -br -4 addr; lsblk; df -h' h_guest "$role" g_preflight;
    done;
    printf '\n── Результат проверки ──\nПроверка готовности: сбоев %s.\n' "$failures";
    (( failures == 0 ))
}
h_key_entries () 
{ 
    local role=$1 address=$2 port=$3 public_keys key host;
    public_keys=$(h_guest "$role" g_ssh_keys) || return 1;
    host=$address;
    [[ $port == 22 ]] || host="[$address]:$port";
    while IFS= read -r key; do
        printf '%s %s\n' "$host" "$key";
    done <<< "$public_keys"
}
h_setup_ansible () 
{ 
    local role keys entry;
    keys=;
    for role in hq_srv hq_cli hq_rtr br_rtr;
    do
        if ! entry=$(h_key_entries "$role" "${ADDRESS[$role]}" "${SSH_PORT[$role]}"); then
            g_fail "Не получены публичные SSH-ключи ${NAME[$role]}.";
            return 1;
        fi;
        keys+="$entry"'
';
    done;
    h_guest br_srv g_ansible "$keys"
}
h_apply () 
{ 
    local step=$1 requirements=$2 title=$3 role=$4 required;
    shift 4;
    labels[$step]="$title · ${NAME[$role]}";
    for required in $requirements;
    do
        if [[ -z ${completed[$required]:-} ]]; then
            printf '  %s · %s ... ПРОПУЩЕНО. Сначала нужен шаг «%s».\n' "${NAME[$role]}" "$title" "${labels[$required]}";
            skipped=$((skipped+1));
            return 0;
        fi;
    done;
    if h_report "$title" "$role" "$@"; then
        completed[$step]=1;
    else
        failures=$((failures+1));
    fi
}
h_package_install () 
{ 
    h_guest "$1" g_install
}
h_package_install_report () 
{ 
    local role=$1 rc=$2 output=$3;
    labels[packages-$role]="Установка недостающих пакетов · ${NAME[$role]}";
    printf '\n── %s · VMID %s ──\n' "${NAME[$role]}" "${ID[$role]}";
    if (( rc == 0 )); then
        completed[packages-$role]=1;
        if [[ $output == *'Установлены и проверены: '* ]]; then
            echo '    Установлены и проверены';
            awk '/^Установлены и проверены: / {for (i=4;i<=NF;i++) print "      • "$i}' <<< "$output";
            if [[ $output == *'Установлены с основного HTTPS-репозитория ALT p11.'* ]]; then
                echo '    Источник · ALT Linux p11 по HTTPS';
            fi;
        else
            echo '    Все нужные пакеты уже установлены.';
        fi;
    else
        failures=$((failures+1));
        echo '    ОШИБКА установки';
        sed -n 's/^К установке: /    Пакеты · /p' <<< "$output";
        if [[ $output == *'Причина: '* ]]; then
            sed -n 's/^Причина: /    Причина · /p' <<< "$output";
        else
            awk '/^(E:|Ошибка|После APT)/ {reason=$0} END {if (reason) print "    "reason}' <<< "$output";
        fi;
    fi
}
h_configure () 
{ 
    local role failures=0 skipped=0;
    local -A completed=() labels=();
    if [[ -z ${AD_ADMIN_PASSWORD:-} || $AD_ADMIN_PASSWORD == *[[:cntrl:]]* ]]; then
        echo 'Настройка заблокирована. Укажите действующий пароль Samba AD в переменной AD_ADMIN_PASSWORD в начале файла.' 1>&2;
        return 1;
    fi;
    h_preflight || { 
        echo 'Настройка заблокирована. Исправьте ошибки готовности.';
        return 1
    };
    printf '\n── Установка пакетов ──\n';
    run_package_jobs h_package_install h_package_install_report "${ROLES[@]}" || return 1;
    printf '\n── 0. Синхронизация времени ──\n';
    for role in isp hq_srv hq_cli br_rtr br_srv;
    do
        h_apply "chrony-$role" "packages-$role" '0. Chrony' "$role" 'journalctl -u chronyd; chronyc -n sources' h_guest "$role" g_chrony;
    done;
    printf '\n── 1. Домен и права пользователей ──\n';
    h_apply samba 'packages-br_srv' '1. Samba AD' br_srv 'journalctl -u samba; testparm -s; samba-tool domain info 127.0.0.1' h_guest br_srv g_ad_dc;
    h_apply ad_password 'samba' "1. Срок пароля $AD_ADMIN" br_srv 'Проверьте срок пароля в Samba AD и параметры AD_RENEW, AD_ADMIN_PASSWORD.' h_guest br_srv g_ad_password;
    local credential=unavailable;
    if [[ -n ${completed[ad_password]:-} ]]; then
        credential=ready;
    fi;
    h_apply join 'packages-hq_cli samba chrony-hq_cli chrony-br_srv' '1. Вступление в AD' hq_cli 'system-auth status; net ads testjoin; journalctl -u sssd' h_guest hq_cli g_ad_client "$credential";
    h_apply sudo 'join' "1. Роль $AD_GROUP:wheel и sudo для cat, grep, id" hq_cli 'cat /etc/role; visudo -c; sudo -l -U пользователя' h_guest hq_cli g_sudo_config;
    printf '\n── 2–3. Диски и сетевые папки ──\n';
    h_apply raid 'packages-hq_srv' '2. RAID 0' hq_srv 'lsblk -f; mdadm --detail /dev/md0; findmnt /raid' h_guest hq_srv g_raid_configure;
    h_apply nfs 'raid' '3. Экспорт NFS' hq_srv 'exportfs -v; systemctl status nfs-server' h_guest hq_srv g_nfs_server;
    h_apply mount 'packages-hq_cli nfs' '3. Автомонтирование NFS' hq_cli 'findmnt --fstab --mountpoint /mnt/nfs; journalctl -u mnt-nfs.mount' h_guest hq_cli g_nfs_client;
    printf '\n── 5. Управление через Ansible ──\n';
    for role in hq_cli hq_rtr br_rtr;
    do
        h_apply "ssh-$role" '' 'Запуск SSH для Ansible' "$role" 'sshd -t; systemctl status sshd; journalctl -u sshd' h_guest "$role" g_prepare_ssh;
    done;
    h_apply ansible 'packages-br_srv packages-hq_cli packages-hq_srv packages-hq_rtr packages-br_rtr ssh-hq_cli ssh-hq_rtr ssh-br_rtr' '5. Ansible' br_srv 'cd /etc/ansible; ansible-inventory --list; ansible all -m ping' h_setup_ansible;
    printf '\n── 6–7. Веб-приложения ──\n';
    h_apply docker 'packages-br_srv' '6. Docker Compose' br_srv 'cd /opt/module2/testapp; docker compose ps --all; docker compose logs --tail=50; ss -lntp' h_guest br_srv g_docker;
    h_apply apache 'packages-hq_srv' '7. Apache и MariaDB' hq_srv 'journalctl -u httpd2 -u mysqld; apachectl2 configtest' h_guest hq_srv g_apache;
    printf '\n── 8. Проброс портов ──\n';
    h_apply dnat-hq 'packages-hq_rtr' '8. Проброс портов SSH и HTTP' hq_rtr 'iptables -t nat -nvL PREROUTING; iptables -nvL FORWARD' h_guest hq_rtr g_nat hq_srv "$HQ_WEB_PORT";
    h_apply dnat-br 'packages-br_rtr' '8. Проброс портов SSH и HTTP' br_rtr 'iptables -t nat -nvL PREROUTING; проверьте маршрутизацию и BR-FW' h_guest br_rtr g_nat br_srv "$BR_WEB_PORT";
    printf '\n── 9. Браузер ──\n';
    h_apply browser '' '9. Яндекс Браузер' hq_cli 'apt-cache policy yandex-browser-stable; rpm -q yandex-browser-stable' h_guest hq_cli g_browser_verify;
    if (( failures || skipped )); then
        printf '\nНастройка выполнена частично. Ошибок: %d. Шагов пропущено: %d.\n' "$failures" "$skipped";
        return 1;
    fi;
    printf '\nНастройка завершена.\n'
}
package_print_line () 
{ 
    local line=$1 shade;
    case $line in 
        '')
            printf '\n';
            return
        ;;
        '  Требуют установки'*)
            shade=91
        ;;
        '── '* | '  Установлены'* | '  Общая команда '* | '    • '*)
            shade='1;36'
        ;;
        '    ↳ В работе · '*)
            shade='2;36'
        ;;
        '  ГОТОВО · '* | '    Установлены и проверены'* | '    Все нужные пакеты уже установлены.' | *' ... ГОТОВО')
            shade=92
        ;;
        '  Недоступны'* | '  Проверка пропущена.'* | '  Не удалось проверить пакеты.'* | '  Загрузка APT: '* | '    ОШИБКА установки' | *' ... ОШИБКА')
            shade=91
        ;;
        'ВМ с ошибками: 0.')
            shade=92
        ;;
        'ВМ с ошибками: '*)
            shade=91
        ;;
        *)
            shade=36
        ;;
    esac;
    printf '\033[%sm%s\033[0m\n' "$shade" "$line"
}
package_role_name () 
{ 
    printf '%s' "${NAME[$1]}"
}
package_job_results () 
{ 
    ( local worker=$1 dir role pid rc;
    shift;
    local -A running=();
    umask 077;
    dir=$(mktemp -d "${TMPDIR:-/tmp}/package-jobs.XXXXXXXX") || return 1;
    trap 'rm -f -- "$dir"/job.*; rmdir -- "$dir"' EXIT;
    while (( $# || ${#running[@]} )); do
        while (( $# && ${#running[@]} < 2 )); do
            role=$1;
            shift;
            printf '%s\0%s\0%s\0' "$role" start '';
            ( trap - EXIT;
            "$worker" "$role" ) < /dev/null > "$dir/job.$role" 2>&1 & running[$!]=$role;
        done;
        for pid in "${!running[@]}";
        do
            if kill -0 "$pid" 2> /dev/null; then
                continue;
            fi;
            rc=0;
            wait "$pid" || rc=$?;
            role=${running[$pid]};
            printf '%s\0%s\0' "$role" "$rc";
            cat -- "$dir/job.$role";
            printf '\0';
            unset 'running[$pid]';
        done;
        if (( ${#running[@]} )); then
            sleep 0.2;
        fi;
    done )
}
run_package_jobs () 
{ 
    local worker=$1 report=$2 results producer job_role job_rc job_output;
    shift 2;
    exec {results}< <(package_job_results "$worker" "$@");
    producer=$!;
    while IFS= read -r -d '' job_role && IFS= read -r -d '' job_rc && IFS= read -r -d '' job_output; do
        if [[ $job_rc == start ]]; then
            printf '    ↳ В работе · %s\n' "$(package_role_name "$job_role")";
        else
            "$report" "$job_role" "$job_rc" "$job_output";
        fi;
    done <&"$results";
    exec {results}>&-;
    wait "$producer"
}
g_probe () 
{ 
    (( EUID == 0 )) || { 
        printf '%s\n' 'Гостевой агент запускает команды без прав root.' 1>&2;
        exit 1
    };
    printf 'QGA: %s\n' "$(hostname)";
    exit 37
}
g_preflight_ssh () 
{ 
    local role=$1 address=${ADDRESS[$1]} port=${SSH_PORT[$1]};
    if ! ip -o -4 addr show | awk -v ip="$address" '
        {split($4, a, "/"); if (a[1] == ip) found=1}
        END {exit !found}'; then
        g_fail "IPv4 $address не назначен на этой ВМ.";
        return 1;
    fi;
    if timeout 5 bash -c '
        exec 3<>"/dev/tcp/$1/$2" || exit 1
        while IFS= read -r line <&3; do
            case $line in
                SSH-2.0-*|SSH-1.99-*) exit 0 ;;
                SSH-*) exit 1 ;;
            esac
        done
        exit 1
    ' bash "$address" "$port"; then
        printf 'SSH отвечает на %s:%s.\n' "$address" "$port";
    else
        ss -H -ltnp "( sport = :$port )" 1>&2 || :;
        g_fail "На $address:$port нет ответа SSH. Проверьте Port и ListenAddress в конфигурации sshd.";
    fi
}
g_preflight () 
{ 
    local role=$1;
    printf 'Гость: %s\n' "$(hostname)";
    grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release;
    if [[ $role == br_srv ]]; then
        g_dc_state;
    fi;
    g_network "$role";
    g_free /var/cache/apt 200;
    case $role in 
        hq_srv)
            g_free /usr 600;
            g_free /var/lib 650;
            g_raid_disks;
            g_iso "$HQ_ISO" "$ISO_PHP" "$ISO_LOGO" "$ISO_SQL"
        ;;
        br_srv)
            g_free /usr 450;
            if [[ $DC_STATE == new ]]; then
                g_dc_new_parameters;
            fi;
            g_iso "$BR_ISO" "$ISO_COMPOSE" "$ISO_SITE" "$ISO_DB";
            local archive_bytes docker_root=/var/lib docker_needed;
            archive_bytes=$(stat -c '%s' -- "$ISO_MOUNT/$ISO_SITE" "$ISO_MOUNT/$ISO_DB" | awk '{sum += $1} END {printf "%.0f", sum}');
            if command -v docker > /dev/null && systemctl is-active --quiet docker; then
                docker_root=$(docker info --format '{{.DockerRootDir}}');
            else
                if [[ -d /var/lib/docker ]]; then
                    docker_root=/var/lib/docker;
                fi;
            fi;
            docker_needed=$(( 300 + 2*(archive_bytes/1048576+1) ));
            g_free "$docker_root" "$docker_needed"
        ;;
        hq_cli)
            g_free /usr 800
        ;;
        hq_rtr | br_rtr)
            g_firewall_backend
        ;;
    esac
}
g_install () 
{ 
    local package;
    local -a missing=();
    g_packages "$1";
    for package in "${PACKAGES[@]}";
    do
        if ! g_installed "$package" > /dev/null; then
            if g_cached "$package"; then
                printf 'RPM в кэше APT, требуется установка: %s\n' "$package";
            fi;
            missing+=("$package");
        fi;
    done;
    (( ${#missing[@]} )) || return 0;
    printf 'К установке: %s\n' "${missing[*]}";
    g_install_packages "${missing[@]}";
    for package in "${missing[@]}";
    do
        g_installed "$package" > /dev/null || g_fail "После APT компонент $package не готов. Для Compose проверьте docker compose version.";
    done;
    printf 'Установлены и проверены: %s\n' "${missing[*]}"
}
g_prepare_ssh () 
{ 
    local role=$1 port=${SSH_PORT[$1]};
    ssh-keygen -A || { 
        g_fail 'Не удалось создать недостающие ключи SSH.';
        return 1
    };
    sshd -t || { 
        g_fail 'Конфигурация SSH не прошла проверку sshd -t.';
        return 1
    };
    sshd -T | grep -Fx "port $port" > /dev/null || { 
        g_fail "Порт SSH в конфигурации отличается от значения $port из SSH_PORT.";
        return 1
    };
    systemctl enable --now sshd || g_fail 'Не удалось включить службу sshd.'
}
g_chrony () 
{ 
    local role=$1 configuration=/etc/chrony.conf before;
    [[ -f $configuration ]] || g_fail "Отсутствует $configuration.";
    before=$(sha256sum "$configuration");
    { 
        awk '
            /^# BEGIN module2 chrony$/ {skip=1; next}
            /^# END module2 chrony$/ {skip=0; next}
            !skip && $1 ~ /^(server|pool|peer|sourcedir|confdir|include|local|allow|deny|bindaddress|binddevice|port|makestep)$/ {$0="# module2: " $0}
            !skip {saved[++count]=$0; if (NF) last=count}
            END {for(i=1;i<=last;i++) print saved[i]}
        ' "$configuration";
        printf '\n# BEGIN module2 chrony\nmakestep 1.0 3\n';
        if [[ $role == isp ]]; then
            printf 'server %s iburst prefer minstratum 4\nlocal stratum 5\nallow %s\n' "$NTP_UPSTREAM" "$NTP_ALLOW";
        else
            printf 'server %s iburst\nport 0\n' "${NTPS[$role]}";
        fi;
        printf '# END module2 chrony\n'
    } | g_write "$configuration" 0644;
    chronyd -p -f "$configuration" > /dev/null;
    systemctl enable chronyd;
    if [[ $before != "$(sha256sum "$configuration")" ]] || ! systemctl is-active --quiet chronyd; then
        systemctl restart chronyd;
    fi;
    g_chrony_verify "$role"
}
g_ad_dc () 
{ 
    local users i login marker=/var/lib/module2/samba-bootstrap info;
    local pending_domain pending_forwarder;
    exec 9> /run/module2-samba.lock;
    flock -n 9 || g_fail 'На BR-SRV уже выполняется настройка Samba DC.';
    g_dc_state;
    if [[ -f $marker ]]; then
        { 
            read -r pending_domain;
            read -r pending_forwarder
        } < "$marker";
        [[ $pending_domain == "${AD_DOMAIN,,}" && -n $pending_forwarder ]] || g_fail "Найдена незавершённая настройка другого домена в $marker.";
    fi;
    if [[ $DC_STATE == new ]]; then
        g_dc_new_parameters;
        install -d -m 0700 /var/lib/module2;
        pending_forwarder=$DC_FORWARDER;
        printf '%s\n%s\n' "${AD_DOMAIN,,}" "$pending_forwarder" | g_write "$marker" 0600;
        g_dc_provision;
    fi;
    if [[ -f $marker ]]; then
        if [[ $DC_STATE != ready ]]; then
            awk -v server="${ADDRESS[br_srv]}" -v forwarder="$pending_forwarder" '
                tolower($0) ~ /^[[:space:]]*\[global\][[:space:]]*$/ {
                    print
                    print "\tinterfaces = 127.0.0.1 " server
                    print "\tbind interfaces only = yes"
                    print "\tdns forwarder = " forwarder
                    next
                }
                tolower($0) !~ /^[[:space:]]*(interfaces|bind interfaces only|dns forwarder)[[:space:]]*=/ {print}
            ' /etc/samba/smb.conf | g_write /etc/samba/smb.conf 0644;
            testparm -s > /dev/null;
            g_write /etc/krb5.conf 0644 < /var/lib/samba/private/krb5.conf;
        fi;
    fi;
    if [[ $DC_STATE != ready ]]; then
        g_dc_start;
    fi;
    if [[ -f $marker ]]; then
        g_dc_dns;
        rm -- "$marker";
    fi;
    info=$(g_dc_query);
    g_dc_check_domain "$info";
    samba-tool domain passwordsettings set --min-pwd-length=8 --account-lockout-threshold=5;
    if ! samba-tool group show "$AD_GROUP" > /dev/null 2>&1; then
        samba-tool group add "$AD_GROUP";
    fi;
    users=$(samba-tool group listmembers "$AD_GROUP");
    for i in {1..5};
    do
        login=$AD_PREFIX$i;
        if ! samba-tool user show "$login" > /dev/null 2>&1; then
            samba-tool user create "$login" "$AD_USER_PASSWORD" > /dev/null 2>&1 || g_fail "Не удалось создать $login. Проверьте сложность пароля и журнал Samba.";
        fi;
        if ! grep -Fxiq -- "$login" <<< "$users"; then
            samba-tool group addmembers "$AD_GROUP" "$login";
        fi;
    done;
    g_ad_members
}
g_ad_password () 
{ 
    local AD_EXPIRED;
    g_ad_expiry;
    if (( AD_EXPIRED )); then
        [[ ${AD_RENEW:-нет} == да ]] || { 
            g_fail "Пароль $AD_ADMIN истёк. Обновите его на BR-SRV или задайте AD_RENEW=да и укажите новый пароль в AD_ADMIN_PASSWORD.";
            return 1
        };
        if ! printf '%s\n%s\n' "$AD_ADMIN_PASSWORD" "$AD_ADMIN_PASSWORD" | samba-tool user setpassword "$AD_ADMIN" > /dev/null 2>&1; then
            g_fail "Samba не приняла новый пароль $AD_ADMIN. Проверьте сложность и историю паролей.";
            return 1;
        fi;
        g_ad_expiry;
        (( ! AD_EXPIRED )) || g_fail "После сброса пароль $AD_ADMIN всё ещё просрочен.";
        echo "Пароль $AD_ADMIN был просрочен и обновлён (AD_RENEW=да).";
    fi
}
g_ad_client () 
{ 
    local current attempt dns_error join_output joined=0;
    if ! g_ad_dns_check > /dev/null 2>&1; then
        g_ad_dns_config hq_cli "$AD_DNS" "$CLI_IF";
        for ((attempt=1; attempt<=6; attempt++))
        do
            if dns_error=$(g_ad_dns_check 2>&1); then
                break;
            fi;
            if (( attempt == 6 )); then
                printf '%s\n' "$dns_error" 1>&2;
                return 1;
            fi;
            sleep 2;
        done;
    fi;
    chronyc waitsync 30 1 0 2 || g_fail 'HQ-CLI не синхронизировал часы перед вступлением в домен.';
    current=$(system-auth status);
    if [[ ${current,,} == ad\ * ]]; then
        [[ "${current,,} " == "ad ${AD_DOMAIN,,} ${AD_HOST,,} "* ]] || { 
            g_fail "HQ-CLI уже использует другую конфигурацию AD: $current.";
            return 1
        };
        if net ads testjoin; then
            joined=1;
        fi;
    fi;
    if (( ! joined )); then
        [[ ${2:-ready} == ready ]] || g_fail "Вступление требует действующего пароля $AD_ADMIN. См. результат проверки на BR-SRV.";
        if ! join_output=$(system-auth write ad "$AD_DOMAIN" "$AD_HOST" "$AD_WORKGROUP" "$AD_ADMIN" "$AD_ADMIN_PASSWORD" 2>&1); then
            join_output=${join_output//"$AD_ADMIN_PASSWORD"/[скрыто]};
            if [[ $join_output == *'Perhaps the password has expired'* ]]; then
                g_fail "Проверьте срок пароля $AD_ADMIN в Samba AD. Для вступления HQ-CLI нужен действующий пароль в AD_ADMIN_PASSWORD.";
                return 1;
            fi;
            printf '%s\n' "$join_output" | awk '/Failed to join domain|Kerberos|KDC|preauthentication|[Ww]rong password|Unknown administrator|NT_STATUS_|is required for join/ {print "Причина: " $0}';
            g_fail "Не удалось присоединить HQ-CLI к $AD_DOMAIN. Проверьте DNS, время и учётную запись.";
            return 1;
        fi;
    fi;
    systemctl enable --now sssd;
    if (( ! joined )); then
        systemctl restart sssd;
    fi;
    net ads testjoin || g_fail "HQ-CLI не подтвердил членство в $AD_DOMAIN."
}
g_sudo_config () 
{ 
    local group gid attempt role_name;
    for attempt in {1..10};
    do
        if group=$(getent group "$AD_GROUP@$AD_DOMAIN"); then
            break;
        fi;
        sleep 2;
    done;
    [[ -n $group ]] || g_fail "SSSD не нашёл $AD_GROUP@$AD_DOMAIN после вступления в AD.";
    role_name=${group%%:*};
    [[ ${role_name,,} == "${AD_GROUP,,}" || ${role_name,,} == "${AD_GROUP,,}@${AD_DOMAIN,,}" ]] || g_fail "Неожиданное имя группы SSSD: $role_name.";
    IFS=: read -r _ _ gid _ <<< "$group";
    [[ $gid =~ ^[0-9]+$ && $gid != 0 ]] || g_fail "Некорректный GID группы $AD_GROUP.";
    [[ $(getent group "$role_name" | cut -d: -f3) == "$gid" ]] || g_fail "Имя $role_name занято другой группой.";
    local sudo_mode stock=/etc/sudoers.d/99-sudopw;
    sudo_mode=$(stat -c '%a' /etc/sudoers);
    [[ $sudo_mode == 400 || $sudo_mode == 440 ]] || g_fail 'Проверьте режим /etc/sudoers (0400 или 0440).';
    if [[ -f $stock && ! -L $stock && $(stat -c '%u:%a' "$stock") == 0:700 && $(rpm -qf --qf '%{NAME}' "$stock" 2> /dev/null) == sudo ]]; then
        chmod "$sudo_mode" "$stock";
    fi;
    visudo -c || g_fail 'Проверьте синтаксис и режимы файлов sudoers командой visudo -c.';
    grep -Eq '^[[:space:]]*User_Alias[[:space:]]+WHEEL_USERS[[:space:]]*=[[:space:]]*%wheel[[:space:]]*$' /etc/sudoers || g_fail 'Проверьте User_Alias WHEEL_USERS = %wheel в /etc/sudoers.';
    local legacy=/etc/sudoers.d/70-module2-hq;
    if [[ -e $legacy ]]; then
        [[ ! -L $legacy && $(< "$legacy") =~ ^%#$gid[[:space:]]ALL=\(root\)[[:space:]](/usr)?/bin/cat,[[:space:]](/usr)?/bin/grep,[[:space:]]/usr/bin/id$ ]] || g_fail "Файл $legacy изменён. Проверьте его перед настройкой sudo.";
    fi;
    SUDO_TEMP=$(mktemp -d /etc/.module2-sudo.XXXXXXXX);
    trap 'rm -rf -- "$SUDO_TEMP"' EXIT;
    cp -p /etc/sudoers "$SUDO_TEMP/original";
    grep -Fvx -f <(g_sudo_policy) /etc/sudoers > "$SUDO_TEMP/new";
    g_sudo_policy >> "$SUDO_TEMP/new";
    chmod "$sudo_mode" "$SUDO_TEMP/new";
    visudo -cf "$SUDO_TEMP/new" || g_fail 'Конфликт SHELLCMD. Исходный sudoers оставлен без изменений.';
    SUDO_ROLE='';
    trap 'rc=$?; if (( rc )); then
        mv -fT "$SUDO_TEMP/original" /etc/sudoers
        if [[ -e $SUDO_TEMP/legacy ]]; then mv "$SUDO_TEMP/legacy" /etc/sudoers.d/70-module2-hq; fi
        if [[ -n $SUDO_ROLE ]]; then roledel "$SUDO_ROLE" wheel; fi
    fi; rm -rf -- "$SUDO_TEMP"' EXIT;
    if [[ -f $legacy ]]; then
        mv "$legacy" "$SUDO_TEMP/legacy";
    fi;
    mv -fT "$SUDO_TEMP/new" /etc/sudoers;
    if ! grep -Fxq -- "$role_name:wheel" /etc/role; then
        command -v roledel > /dev/null || g_fail 'Не найден roledel из libnss-role.';
        roleadd "$role_name" wheel || g_fail "Не удалось связать $role_name с wheel.";
        SUDO_ROLE=$role_name;
    fi;
    g_sudo_check;
    trap 'rm -rf -- "$SUDO_TEMP"' EXIT
}
g_raid_configure () 
{ 
    local signatures fs_type fs_uuid md_uuid scan;
    g_raid_disks;
    if [[ ! -b /dev/md0 ]]; then
        mdadm --create /dev/md0 --metadata=1.2 --level=0 --raid-devices=2 --run "$RAID_A" "$RAID_B" < /dev/null;
        udevadm settle;
        g_raid_disks;
    fi;
    if [[ ! -b /dev/md0p1 ]]; then
        signatures=$(wipefs -n --noheadings --output TYPE /dev/md0);
        if [[ -z $signatures ]]; then
            parted --script --align optimal /dev/md0 mklabel gpt mkpart primary ext4 1MiB 100%;
        else
            if [[ $signatures != gpt && $signatures != 'gpt
gpt
PMBR' && $signatures != 'gpt
PMBR' ]]; then
                g_fail "На /dev/md0 есть сигнатуры: $signatures.";
            fi;
        fi;
        for _ in {1..5};
        do
            udevadm settle;
            [[ ! -b /dev/md0p1 ]] || break;
            sleep 1;
        done;
    fi;
    g_raid_partition;
    fs_type=$(blkid -s TYPE -o value "$RAID_PART" || :);
    if [[ -z $fs_type ]]; then
        signatures=$(wipefs -n --noheadings --output TYPE "$RAID_PART");
        [[ -z $signatures ]] || g_fail "$RAID_PART имеет сигнатуры: $signatures.";
        mkfs.ext4 "$RAID_PART" < /dev/null;
    else
        [[ $fs_type == ext4 ]] || g_fail "$RAID_PART уже имеет файловую систему $fs_type.";
    fi;
    fs_uuid=$(blkid -s UUID -o value "$RAID_PART");
    md_uuid=$(mdadm --detail --export /dev/md0 | awk -F= '$1=="MD_UUID" {print $2}');
    [[ -n $fs_uuid && -n $md_uuid ]] || g_fail 'Не получен UUID массива или ext4.';
    scan="ARRAY /dev/md0 UUID=$md_uuid";
    if [[ -f /etc/mdadm.conf ]]; then
        awk -v id="$md_uuid" '
            $1=="ARRAY" && $2=="/dev/md0" && index($0,"UUID=" id)==0 {bad=1}
            END{exit bad}
        ' /etc/mdadm.conf || g_fail 'Конфликт /dev/md0 в /etc/mdadm.conf.';
    fi;
    { 
        if [[ -f /etc/mdadm.conf ]]; then
            awk -v id="$md_uuid" '$1!="ARRAY" || index($0,"UUID=" id)==0' /etc/mdadm.conf;
        fi;
        printf '%s\n' "$scan"
    } | g_write /etc/mdadm.conf 0644;
    mkdir -p /raid;
    if ! findmnt -rn --mountpoint /raid > /dev/null; then
        [[ -z $(ls -A /raid) ]] || g_fail 'Каталог /raid уже содержит локальные файлы.';
    fi;
    g_fstab "UUID=$fs_uuid" /raid ext4 defaults 2;
    if ! findmnt -rn --mountpoint /raid > /dev/null; then
        mount /raid;
    fi;
    g_raid_mounted
}
g_nfs_server () 
{ 
    local file owned=/etc/exports.d/module2.exports;
    g_raid_mounted;
    for file in /etc/exports /etc/exports.d/*.exports;
    do
        [[ -f $file && $file != "$owned" ]] || continue;
        if grep -Eq '^[[:space:]]*"?/raid/nfs"?([[:space:]]|$)' "$file"; then
            g_fail "Экспорт /raid/nfs уже задан в $file. Устраните дублирование перед повтором.";
        fi;
    done;
    install -d -m 1777 /raid/nfs;
    install -d -m 0755 /etc/exports.d;
    printf '/raid/nfs %s(rw,sync,root_squash,no_subtree_check)\n' "$NFS_NET" | g_write "$owned" 0644;
    systemctl enable --now nfs-server;
    exportfs -ra;
    g_nfs_policy
}
g_nfs_client () 
{ 
    local source=${ADDRESS[hq_srv]}:/raid/nfs;
    mkdir -p /mnt/nfs;
    g_fstab "$source" /mnt/nfs nfs _netdev,nofail,x-systemd.automount 0;
    if ! findmnt -rn --mountpoint /mnt/nfs -t nfs,nfs4 > /dev/null; then
        timeout 40 mount /mnt/nfs;
    fi
}
g_ssh_keys () 
{ 
    local keys file count=0 key_type key;
    keys=$(sshd -T | awk '$1=="hostkey" {print $2}');
    while IFS= read -r file; do
        [[ -n $file && -r $file.pub ]] || continue;
        read -r key_type key _ < "$file.pub";
        [[ $key_type =~ ^(ssh-|ecdsa-)[a-zA-Z0-9@._+-]+$ && $key =~ ^[a-zA-Z0-9/+=]+$ ]] || g_fail "Не удалось разобрать публичный ключ $file.pub.";
        printf '%s %s\n' "$key_type" "$key";
        count=$((count+1));
    done <<< "$keys";
    (( count > 0 )) || g_fail 'Не найдено публичных ключей действующего SSH-сервера.'
}
g_ansible () 
{ 
    shift;
    local keys=$1 role;
    shift;
    install -d -m 0755 /etc/ansible;
    printf '%s\n' "$keys" | g_write /etc/ansible/module2_known_hosts 0644;
    g_write /etc/ansible/ansible.cfg 0644 <<'ANSIBLE'
[defaults]
inventory = /etc/ansible/hosts
host_key_checking = True
interpreter_python = /usr/bin/python3
ANSIBLE

    for role in hq_srv hq_cli hq_rtr br_rtr;
    do
        set -- "$@" "${NAME[$role]}" "${ADDRESS[$role]}" "${SSH_PORT[$role]}" "${SSH_USER[$role]}" "${SSH_PASSWORD[$role]}";
    done;
    python3 - "$@" <<'PY' |
import json
import sys

values = iter(sys.argv[1:])
hosts = {}
for name, address, port, user, password in zip(values, values, values, values, values):
    hosts[name] = dict(ansible_host=address, ansible_port=int(port),
                       ansible_user=user, ansible_password=password)
print(json.dumps({"all": {"hosts": hosts, "vars": {
    "ansible_connection": "ssh",
    "ansible_ssh_common_args": "-o UserKnownHostsFile=/etc/ansible/module2_known_hosts"
                              " -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes",
}}}, indent=2))
PY
  g_write /etc/ansible/hosts 0600
}
g_docker () 
{ 
    local images image;
    g_iso "$BR_ISO" "$ISO_COMPOSE" "$ISO_SITE" "$ISO_DB";
    systemctl enable --now docker;
    install -d -m 0750 /opt/module2/testapp;
    cd /opt/module2/testapp;
    g_write /opt/module2/testapp/compose.yaml 0600 < "$ISO_MOUNT/$ISO_COMPOSE";
    docker compose config --quiet;
    g_compose_port;
    docker load --input "$ISO_MOUNT/$ISO_SITE";
    docker load --input "$ISO_MOUNT/$ISO_DB";
    images=$(docker compose config --images);
    while IFS= read -r image; do
        docker image inspect "$image" > /dev/null || g_fail "Compose требует образ $image, которого нет после загрузки ISO.";
    done <<< "$images";
    docker compose up -d --no-build --pull never;
    docker compose ps --all;
    local attempt;
    for attempt in {1..10};
    do
        if g_http "http://${ADDRESS[br_srv]}:$BR_WEB_PORT/" "$BR_HTTP_TEXT"; then
            return 0;
        fi;
        sleep 2;
    done;
    g_fail 'Контейнеры запущены, но testapp не отдаёт страницу. Проверьте docker compose logs --tail=50.'
}
g_apache () 
{ 
    local state=/var/lib/module2 dump_hash tables escaped db_unit docroot=/var/www/html;
    local apache_conf=/etc/httpd2/conf/sites-enabled/00-module2.conf apache_group;
    g_iso "$HQ_ISO" "$ISO_PHP" "$ISO_LOGO" "$ISO_SQL";
    db_unit=$(systemctl show -p Id --value mariadb.service) || return 1;
    [[ -n $db_unit ]] || { 
        g_fail 'Не удалось определить имя системной службы MariaDB.';
        return 1
    };
    systemctl enable --now "$db_unit" || { 
        g_fail "Не удалось запустить MariaDB через $db_unit.";
        return 1
    };
    local attempt;
    for attempt in {1..20};
    do
        if mariadb --protocol=socket -N -e 'SELECT 1' > /dev/null 2>&1; then
            break;
        fi;
        sleep 1;
    done;
    mariadb --protocol=socket -N -e 'SELECT 1' > /dev/null || g_fail "MariaDB ($db_unit) не принимает запросы через локальный сокет. Проверьте journalctl -u $db_unit.";
    install -d -m 0700 "$state";
    dump_hash=$(sha256sum < "$ISO_MOUNT/$ISO_SQL");
    dump_hash=${dump_hash%% *};
    mariadb -e 'CREATE DATABASE IF NOT EXISTS webdb;' || { 
        g_fail 'Не удалось открыть или создать базу webdb.';
        return 1
    };
    escaped=${DB_PASSWORD//\\/\\\\};
    escaped=${escaped//\'/\'\'};
    if ! { 
        printf "SET SESSION sql_mode='';\n";
        printf "CREATE USER IF NOT EXISTS 'web'@'localhost' IDENTIFIED BY '%s';\n" "$escaped";
        printf "ALTER USER 'web'@'localhost' IDENTIFIED BY '%s';\n" "$escaped";
        printf "GRANT ALL PRIVILEGES ON webdb.* TO 'web'@'localhost';\n"
    } | mariadb > /dev/null 2>&1; then
        g_fail 'Не удалось настроить web@localhost в MariaDB.';
    fi;
    if [[ -f $state/webdb.sha256 && $(cat "$state/webdb.sha256") == "$dump_hash" ]]; then
        printf '%s\n' 'Импорт этого дампа уже выполнен.';
    else
        tables=$(mariadb --batch --skip-column-names webdb -e 'SHOW TABLES;');
        [[ -z $tables ]] || g_fail 'webdb содержит таблицы, а успешный импорт этого дампа не зарегистрирован. Проверьте БД и сохраните её перед повтором.';
        MYSQL_PWD="$DB_PASSWORD" mariadb --protocol=socket -u web webdb < "$ISO_MOUNT/$ISO_SQL" || { 
            g_fail "Не удалось импортировать $ISO_SQL в webdb под пользователем web.";
            return 1
        };
        g_db_state;
        printf '%s\n' "$dump_hash" | g_write "$state/webdb.sha256" 0600;
    fi;
    g_db_state;
    install -d -m 0755 "$docroot";
    [[ -d ${apache_conf%/*} ]] || g_fail "Не найден каталог виртуальных хостов ${apache_conf%/*}.";
    apache_group=$(g_apachectl -t -D DUMP_RUN_CFG 2>&1 | sed -n 's/^Group: name="\([^"]*\)".*/\1/p');
    [[ -n $apache_group ]] || g_fail 'Не удалось определить рабочую группу Apache.';
    PHP_TEMP=$(mktemp);
    trap 'rm -f -- "$PHP_TEMP"; if mountpoint -q "$ISO_MOUNT"; then umount "$ISO_MOUNT" || :; fi; rmdir "$ISO_MOUNT" || :' EXIT;
    MODULE2_DB_PASSWORD=$DB_PASSWORD python3 - "$ISO_MOUNT/$ISO_PHP" > "$PHP_TEMP" <<'PY'
import os
import pathlib
import re
import sys

source = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8-sig")
for name, value in {
    "username": "web",
    "password": os.environ["MODULE2_DB_PASSWORD"],
    "dbname": "webdb",
}.items():
    php = "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"
    source, count = re.subn(
        r"(?m)^(\s*\$" + name + r"\s*=\s*)(?:'[^'\n]*'|\"[^\"\n]*\")\s*;",
        lambda match: match[1] + php + ";", source)
    if count != 1:
        sys.exit("Причина: в index.php ожидается одно присваивание $" + name)
print(source, end="")
PY

    if command -v php > /dev/null; then
        php -l "$PHP_TEMP";
    fi;
    g_write "$docroot/index.php" 0640 < "$PHP_TEMP";
    chgrp "$apache_group" "$docroot/index.php";
    g_write "$docroot/logo.png" 0644 < "$ISO_MOUNT/$ISO_LOGO";
    { 
        if [[ $HQ_WEB_PORT != 80 ]] && ! grep -ERq "^[[:space:]]*Listen[[:space:]]+([^[:space:]]*:)?$HQ_WEB_PORT([[:space:]]|$)" /etc/httpd2/conf/httpd2.conf /etc/httpd2/conf/ports.conf /etc/httpd2/conf/sites-available 2> /dev/null; then
            printf 'Listen %s\n' "$HQ_WEB_PORT";
        fi;
        cat <<APACHE
<VirtualHost *:$HQ_WEB_PORT>
    ServerName $HQ_WEB_NAME
    ServerAlias ${ADDRESS[hq_srv]} ${WAN_IP[hq_rtr]}
    DocumentRoot "$docroot"
    DirectoryIndex index.php
    <Directory "$docroot">
        Options -Indexes +FollowSymLinks
        AllowOverride None
        Require all granted
    </Directory>
</VirtualHost>
APACHE

    } | g_write "$apache_conf" 0644
    g_apachectl configtest || { 
        g_fail 'Apache отклонил конфигурацию сайта. Выполните apachectl2 configtest.';
        return 1
    };
    g_apachectl -M | grep -E 'php[0-9]*_module' > /dev/null || g_fail 'Не загружен модуль PHP Apache. Проверьте lamp-server и apachectl2 -M.';
    systemctl enable httpd2;
    systemctl restart httpd2 || { 
        g_fail 'Apache не запустился. Проверьте состояние httpd2 и занятость порта сайта.';
        return 1
    };
    g_http "http://${ADDRESS[hq_srv]}:$HQ_WEB_PORT/" "$HQ_HTTP_TEXT";
    g_logo "http://${ADDRESS[hq_srv]}:$HQ_WEB_PORT/logo.png"
}
g_nat () 
{ 
    local role=$1 server=$2 web_port=$3 wan=${WAN_IF[$1]} wan_ip=${WAN_IP[$1]};
    local destination=${ADDRESS[$2]} ssh_port=${SSH_PORT[$2]};
    g_wan "$role";
    g_firewall_backend;
    ip route get "$destination";
    [[ $(systemctl show -p LoadState --value iptables) == loaded ]] || g_fail 'Отсутствует iptables.service для сохранения правил ALT.';
    printf 'net.ipv4.ip_forward = 1\n' | g_write /etc/sysctl.d/90-module2-forwarding.conf 0644;
    if [[ $(sysctl -n net.ipv4.ip_forward) != 1 ]]; then
        sysctl -w net.ipv4.ip_forward=1;
    fi;
    if ! iptables -w -t nat -S MODULE2_DNAT > /dev/null 2>&1; then
        iptables -w -t nat -N MODULE2_DNAT;
    fi;
    if ! iptables -w -t filter -S MODULE2_FORWARD > /dev/null 2>&1; then
        iptables -w -t filter -N MODULE2_FORWARD;
    fi;
    iptables-restore -w --noflush <<RULES
*nat
-F MODULE2_DNAT
-A MODULE2_DNAT -i $wan -d $wan_ip/32 -p tcp --dport $WAN_WEB_PORT -j DNAT --to-destination $destination:$web_port
-A MODULE2_DNAT -i $wan -d $wan_ip/32 -p tcp --dport $WAN_SSH_PORT -j DNAT --to-destination $destination:$ssh_port
COMMIT
*filter
-F MODULE2_FORWARD
-A MODULE2_FORWARD -i $wan -d $destination/32 -p tcp --dport $web_port -m conntrack --ctstate NEW,ESTABLISHED --ctorigdst $wan_ip --ctorigdstport $WAN_WEB_PORT -j ACCEPT
-A MODULE2_FORWARD -i $wan -d $destination/32 -p tcp --dport $ssh_port -m conntrack --ctstate NEW,ESTABLISHED --ctorigdst $wan_ip --ctorigdstport $WAN_SSH_PORT -j ACCEPT
-A MODULE2_FORWARD -o $wan -s $destination/32 -p tcp -m conntrack --ctstate ESTABLISHED --ctorigdst $wan_ip --ctorigdstport $WAN_WEB_PORT -j ACCEPT
-A MODULE2_FORWARD -o $wan -s $destination/32 -p tcp -m conntrack --ctstate ESTABLISHED --ctorigdst $wan_ip --ctorigdstport $WAN_SSH_PORT -j ACCEPT
COMMIT
RULES

    iptables -w -t nat -C PREROUTING -j MODULE2_DNAT 2> /dev/null || iptables -w -t nat -I PREROUTING 1 -j MODULE2_DNAT;
    iptables -w -t filter -C FORWARD -j MODULE2_FORWARD 2> /dev/null || iptables -w -t filter -I FORWARD 1 -j MODULE2_FORWARD;
    iptables-save | g_write /etc/sysconfig/iptables 0600;
    iptables-restore --test < /etc/sysconfig/iptables;
    systemctl enable iptables
}
g_fail () 
{ 
    printf 'Причина: %s\n' "$*" 1>&2;
    return 1
}
g_free () 
{ 
    local dir=$1 minimum=$2 available;
    available=$(df -Pk -- "$dir" | awk 'NR == 2 {print $4}');
    [[ $available =~ ^[0-9]+$ ]] || g_fail "Не удалось получить свободное место для $dir.";
    printf '%s: свободно %s МиБ, требуется ≥ %s МиБ\n' "$dir" "$((available/1024))" "$minimum";
    (( available >= minimum*1024 )) || g_fail "Мало места на ФС с каталогом $dir."
}
g_iso () 
{ 
    local device=$1;
    shift;
    [[ -b $device ]] || g_fail "Нет устройства ISO $device.";
    ISO_MOUNT=$(mktemp -d);
    trap 'if mountpoint -q "$ISO_MOUNT"; then umount "$ISO_MOUNT" || :; fi; rmdir "$ISO_MOUNT" || :' EXIT;
    mount -t iso9660 -o ro,nosuid,nodev,noexec -- "$device" "$ISO_MOUNT" || g_fail "Не удалось смонтировать Additional.iso с $device.";
    local path;
    for path in "$@";
    do
        [[ -s $ISO_MOUNT/$path && -f $ISO_MOUNT/$path && -r $ISO_MOUNT/$path ]] || g_fail "В Additional.iso отсутствует читаемый файл $path.";
        printf 'Additional.iso: %s\n' "$path";
    done
}
g_raid_disk_size () 
{ 
    [[ $1 =~ ^[0-9]+$ ]] && (( $1 >= 900000000 && $1 <= 1200000000 ))
}
g_raid_disk_empty () 
{ 
    local disk=$1 topology holders mounts signatures;
    topology=$(lsblk -nrpo NAME -- "$disk") && holders=$(ls -A -- "/sys/class/block/${disk##*/}/holders") && mounts=$(lsblk -dnro MOUNTPOINTS -- "$disk") && signatures=$(wipefs -n --noheadings --output TYPE -- "$disk") || return 2;
    [[ $topology == "$disk" && -z $holders && -z $mounts && -z $signatures ]]
}
g_raid_disks () 
{ 
    local disk type bytes geometry inventory md_mounts rc md_name='' mode='автовыбор';
    local -a members=() free_disks=();
    if [[ -n ${DISK_ONE:-} || -n ${DISK_TWO:-} ]]; then
        [[ -n ${DISK_ONE:-} && -n ${DISK_TWO:-} ]] || { 
            g_fail 'Укажите оба диска RAID или включите автовыбор.';
            return 1
        };
        RAID_A=$(readlink -e -- "$DISK_ONE") || { 
            g_fail "Нет диска $DISK_ONE.";
            return 1
        };
        RAID_B=$(readlink -e -- "$DISK_TWO") || { 
            g_fail "Нет диска $DISK_TWO.";
            return 1
        };
        mode='ручной выбор';
    fi;
    if [[ -b /dev/md0 ]]; then
        md_name=$(lsblk -dnro KNAME /dev/md0) || return 1;
        members=(/sys/class/block/"$md_name"/slaves/*);
        [[ ${#members[@]} == 2 && $(cat "/sys/class/block/$md_name/md/level") == raid0 && $(cat "/sys/class/block/$md_name/md/raid_disks") == 2 && -e ${members[0]} && -e ${members[1]} ]] || { 
            g_fail '/dev/md0 уже занят массивом с другим уровнем или числом дисков.';
            return 1
        };
        md_mounts=$(lsblk -nro MOUNTPOINTS -- /dev/md0) || return 1;
        if awk 'NF && $0 !~ /^[[:space:]]*\/raid[[:space:]]*$/ {found=1} END {exit !found}' <<< "$md_mounts"; then
            g_fail '/dev/md0 используется вне /raid. Проверьте разделы и точки монтирования.';
            return 1;
        fi;
        if [[ $mode == автовыбор ]]; then
            RAID_A=/dev/${members[0]##*/};
            RAID_B=/dev/${members[1]##*/};
        fi;
        mode='существующий md0';
    else
        if [[ $mode == автовыбор ]]; then
            inventory=$(lsblk -bdpnro NAME,TYPE,SIZE) || return 1;
            while read -r disk type bytes; do
                [[ $type == disk ]] && g_raid_disk_size "$bytes" || continue;
                if g_raid_disk_empty "$disk"; then
                    free_disks+=("$disk");
                else
                    rc=$?;
                    if (( rc != 1 )); then
                        g_fail "Не удалось безопасно проверить диск $disk.";
                        return 1;
                    fi;
                fi;
            done <<< "$inventory";
            if (( ${#free_disks[@]} != 2 )); then
                g_fail "Нужно ровно два свободных диска около 1 ГБ. Найдено ${#free_disks[@]} (${free_disks[*]:-нет}). Проверьте lsblk или укажите оба диска в DISK_ONE и DISK_TWO.";
                return 1;
            fi;
            RAID_A=${free_disks[0]};
            RAID_B=${free_disks[1]};
        fi;
    fi;
    [[ $RAID_A != "$RAID_B" ]] || { 
        g_fail 'Оба пути RAID указывают на один диск.';
        return 1
    };
    for disk in "$RAID_A" "$RAID_B";
    do
        [[ -b $disk ]] || { 
            g_fail "$disk не является блочным устройством.";
            return 1
        };
        geometry=$(lsblk -bdnro TYPE,SIZE -- "$disk") || return 1;
        read -r type bytes <<< "$geometry";
        [[ $type == disk ]] && g_raid_disk_size "$bytes" || { 
            g_fail "$disk: нужен целый дополнительный диск около 1 ГБ (получено $bytes байт).";
            return 1
        };
        if [[ -n $md_name ]]; then
            [[ -e /sys/class/block/$md_name/slaves/${disk##*/} ]] || { 
                g_fail "$disk не входит в существующий /dev/md0.";
                return 1
            };
        else
            g_raid_disk_empty "$disk" || { 
                g_fail "$disk занят, содержит разделы или сигнатуры либо не читается. Проверьте lsblk.";
                return 1
            };
        fi;
    done;
    printf 'Диски RAID: %s и %s (%s)\n' "$RAID_A" "$RAID_B" "$mode"
}
g_network () 
{ 
    local role=$1 addr=${ADDRESS[$1]} prefix=${MASK[$1]} routes ip_lines;
    ip_lines=$(ip -o -4 addr show);
    ip -br -4 addr;
    routes=$(ip -4 route show default);
    printf '%s\n' "$routes";
    if [[ -n $addr ]]; then
        awk -v expected="$addr" -v prefix="$prefix" '
            {split($4,a,"/"); if (a[1]==expected && (prefix=="" || a[2]==prefix)) found=1}
            END {exit !found}' <<< "$ip_lines" || g_fail "Не назначен IPv4/префикс $addr/${prefix:-*}.";
    fi;
    if [[ -n ${GATEWAY[$role]} ]]; then
        awk -v gw="${GATEWAY[$role]}" '{for(i=1;i<NF;i++) if($i=="via" && $(i+1)==gw) found=1} END{exit !found}' <<< "$routes" || g_fail "Не найден маршрут по умолчанию через ${GATEWAY[$role]}.";
    fi;
    if [[ -n ${DNS[$role]} ]]; then
        if [[ $role == br_srv && ${DC_STATE:-} == ready && $(awk '$1=="nameserver" {print $2; exit}' /etc/resolv.conf) == 127.0.0.1 ]]; then
            printf 'DNS BR-SRV: локальный Samba DC.\n';
        else
            if [[ $role == hq_cli ]] && grep -Fxq "nameserver $AD_DNS" /etc/resolv.conf; then
                printf 'HQ-CLI использует DNS Samba AD %s.\n' "$AD_DNS";
            else
                awk -v dns="${DNS[$role]}" '$1=="nameserver" && $2==dns {found=1} END{exit !found}' /etc/resolv.conf || g_fail "В /etc/resolv.conf отсутствует DNS ${DNS[$role]}.";
            fi;
        fi;
    fi;
    if [[ -n ${WAN_IF[$role]:-} ]]; then
        g_wan "$role";
    fi
}
g_wan () 
{ 
    local role=$1;
    ip -o -4 addr show dev "${WAN_IF[$role]}" | awk -v expected="${WAN_IP[$role]}" '{split($4,a,"/"); if(a[1]==expected) found=1} END{exit !found}' || g_fail "На ${WAN_IF[$role]} не назначен WAN-адрес ${WAN_IP[$role]}."
}
g_firewall_backend () 
{ 
    if systemctl is-active --quiet nftables || systemctl is-enabled --quiet nftables || systemctl is-active --quiet firewalld || systemctl is-enabled --quiet firewalld; then
        g_fail 'Маршрутизатор управляется nftables/firewalld. Для этого сценария нужен iptables.service.';
    fi
}
g_dc_query () 
{ 
    samba-tool domain info "${ADDRESS[br_srv]}" 2> /dev/null || samba-tool domain info 127.0.0.1
}
g_dc_check_domain () 
{ 
    awk -v domain="$AD_DOMAIN" 'tolower($1)=="domain" && tolower($NF)==tolower(domain) {okay=1} END{exit !okay}' <<< "$1" || g_fail "Действующий Samba DC обслуживает другой домен. Ожидается $AD_DOMAIN."
}
g_dc_state () 
{ 
    local info role='' realm='' private=/var/lib/samba/private directory;
    if command -v samba-tool > /dev/null && info=$(g_dc_query 2> /dev/null); then
        g_dc_check_domain "$info";
        DC_STATE=ready;
        printf 'Samba DC: домен %s отвечает.\n' "$AD_DOMAIN";
        return;
    fi;
    if [[ -s /etc/samba/smb.conf ]] && command -v testparm > /dev/null; then
        role=$(testparm -s --parameter-name='server role' 2> /dev/null) || g_fail 'Не удалось прочитать smb.conf. Проверьте конфигурацию командой testparm.';
        realm=$(testparm -s --parameter-name=realm 2> /dev/null);
        private=$(testparm -s --parameter-name='private dir' 2> /dev/null);
    fi;
    if [[ $role == 'active directory domain controller' ]]; then
        [[ ${realm,,} == "${AD_DOMAIN,,}" && -s $private/sam.ldb ]] || g_fail "Обнаружена конфигурация AD, но её домен или база sam.ldb не совпадает с ожидаемым состоянием. Проверьте smb.conf и $private.";
        DC_STATE=offline;
        printf 'Samba DC: найдена база %s. При настройке скрипт попытается запустить службу.\n' "$AD_DOMAIN";
        return;
    fi;
    for directory in "$private" /var/lib/samba/private;
    do
        if [[ -e $directory/sam.ldb || -e $directory/sam.ldb.d || -e $directory/secrets.ldb || -e $directory/secrets.tdb ]]; then
            g_fail "В $directory есть данные Samba. Сначала проверьте существующий домен и smb.conf.";
        fi;
    done;
    [[ -z $realm && ( -z $role || $role == 'standalone server' ) && -z $(ls -A /var/lib/samba/sysvol 2> /dev/null || :) ]] || g_fail 'В smb.conf или sysvol найдены следы существующей конфигурации Samba. Сначала проверьте их.';
    DC_STATE=new;
    printf 'Samba DC: домен ещё не создан. Он будет создан при настройке.\n'
}
g_dc_new_parameters () 
{ 
    local server=${ADDRESS[br_srv]} listeners candidate resolvers;
    DC_HOST=${NAME[br_srv],,};
    [[ $DC_HOST =~ ^[a-z0-9][a-z0-9-]{0,14}$ && $DC_HOST != *- ]] || g_fail 'Для нового DC имя BR-SRV должно быть коротким DNS-именем до 15 символов.';
    [[ $AD_DOMAIN =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$ && $AD_WORKGROUP =~ ^[A-Z0-9][A-Z0-9-]{0,14}$ && $AD_WORKGROUP != *- ]] || g_fail 'Для нового DC проверьте имя DNS-домена и имя рабочей группы до 15 символов.';
    [[ ${AD_ADMIN,,} == administrator ]] || g_fail 'Для нового DC укажите встроенную учётную запись Administrator и её начальный пароль.';
    [[ $AD_DNS == "$server" ]] || g_fail "Для нового DC DNS на HQ-CLI должен указывать на BR-SRV ($server).";
    ip -o -4 addr show | awk -v ip="$server" '{split($4,a,"/"); if(a[1]==ip) found=1} END{exit !found}' || g_fail "На BR-SRV отсутствует назначенный IPv4 $server.";
    listeners=$(ss -H -lntu | awk -v ip="$server" '
        $5 ~ /:(53|88|135|139|389|445|464|636|3268|3269)$/ {
            host=$5; sub(/:[0-9]+$/, "", host)
            if (host==ip || host=="127.0.0.1" || host=="0.0.0.0" || host=="*" || host=="[::]") print $5
        }');
    [[ -z $listeners ]] || g_fail "На BR-SRV заняты порты Samba AD: $listeners. Определите службу командой ss -lntup.";
    DC_FORWARDER=$AD_FORWARDER;
    if [[ -z $DC_FORWARDER ]]; then
        resolvers=$(awk '$1=="nameserver" {print $2}' /etc/resolv.conf);
        if command -v resolvectl > /dev/null; then
            resolvers+='
'$(resolvectl dns 2> /dev/null | awk -F ': ' 'NF>1 {print $2}' | tr ' ' '\n' || :);
        fi;
        while IFS= read -r candidate; do
            if [[ $candidate =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ && $candidate != 127.* && $candidate != 0.0.0.0 && $candidate != "$server" ]]; then
                DC_FORWARDER=$candidate;
                break;
            fi;
        done <<< "$resolvers";
    fi;
    [[ -n $DC_FORWARDER && $DC_FORWARDER != "$server" && $DC_FORWARDER != 127.* && $DC_FORWARDER != 0.0.0.0 ]] || g_fail 'Укажите вышестоящий DNS для BR-SRV, отличный от адресов самого контроллера.'
}
g_installed () 
{ 
    local package=$1 version;
    if [[ $package == docker-compose || $package == docker-compose-v2 ]]; then
        version=$(docker compose version --short 2> /dev/null) || return 1;
        [[ $version =~ ^v?([0-9]+)\. && ${BASH_REMATCH[1]} -ge 2 ]] || return 1;
        printf '%s\n' "$version";
    else
        rpm -q --qf '%{VERSION}-%{RELEASE}\n' "$package" 2> /dev/null;
    fi
}
g_cached () 
{ 
    local file p=$1;
    [[ $p != /* ]] || return 1;
    for file in /var/cache/apt/archives/"$p"[_-]*.rpm;
    do
        [[ -f $file ]] || continue;
        if [[ $(rpm -qp --qf '%{NAME}' "$file" 2> /dev/null) == "$p" ]]; then
            return 0;
        fi;
    done;
    return 1
}
g_packages () 
{ 
    case $1 in 
        isp)
            PACKAGES=(chrony curl openssh-clients sshpass)
        ;;
        hq_rtr)
            PACKAGES=(iptables python3 openssh-server)
        ;;
        br_rtr)
            PACKAGES=(iptables python3 chrony openssh-server)
        ;;
        hq_srv)
            PACKAGES=(mdadm parted e2fsprogs nfs-server nfs-utils chrony lamp-server python3 curl)
        ;;
        br_srv)
            local compose=docker-compose;
            if ! g_installed docker-compose > /dev/null && ! apt-get -s --no-remove install docker-compose > /dev/null 2>&1; then
                compose=docker-compose-v2;
            fi;
            PACKAGES=(chrony ansible-core sshpass openssh-clients docker-engine "$compose" python3 curl bind-utils);
            if ! command -v samba > /dev/null || ! command -v samba-tool > /dev/null || ! command -v testparm > /dev/null; then
                PACKAGES+=(task-samba-dc);
            fi
        ;;
        hq_cli)
            local BROWSER_SOURCE;
            g_browser_source;
            PACKAGES=(task-auth-ad-sssd alterator-auth libnss-role sudo bind-utils nfs-utils nfs-clients chrony python3 curl openssh-server "$BROWSER_SOURCE")
        ;;
    esac
}
apt_large_rpm () 
{ 
    ( local cache=$1 url=$2 name=$3 bytes=$4 digest=$5 parts i start end piece pid failed=0;
    local -a pids=();
    [[ $url == https://ftp.altlinux.org/pub/distributions/ALTLinux/p11/branch/*/RPMS.classic/*.rpm && $name != */* && $name == *.rpm && $bytes =~ ^[0-9]{8,10}$ && $digest =~ ^BLAKE2b:[[:xdigit:]]{128}$ ]] || return 1;
    command -v curl > /dev/null && command -v b2sum > /dev/null || return 1;
    parts=$(mktemp -d "$cache/partial/parts.XXXXXXXX") || return 1;
    trap 'rm -rf -- "$parts"' EXIT;
    for i in {0..3};
    do
        start=$((bytes*i/4));
        end=$((bytes*(i+1)/4-1));
        piece=$parts/$i;
        curl -fsS --connect-timeout 10 --max-time 420 --range "$start-$end" --max-filesize "$((end-start+1))" -o "$piece" "$url" 2> "$piece.err" & pids+=("$!");
    done;
    for pid in "${pids[@]}";
    do
        wait "$pid" || failed=1;
    done;
    (( failed == 0 )) || return 1;
    cat "$parts"/{0,1,2,3} > "$parts/full" || return 1;
    [[ $(stat -c %s "$parts/full") == "$bytes" ]] || return 1;
    printf '%s  %s\n' "${digest#*:}" "$parts/full" | b2sum --check --status || return 1;
    mv -fT "$parts/full" "$cache/$name" )
}
apt_alt_retry () 
{ 
    ( local mode=$1 dir f rc=0 phase='загрузка пакетов' lists=/var/lib/apt/lists;
    shift;
    dir=$(mktemp -d /var/tmp/alt-p11.XXXXXXXX) || return 1;
    trap 'rm -rf -- "$dir"' EXIT;
    for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list;
    do
        [[ -f $f ]] || continue;
        awk '$1=="rpm" && $2=="[p11]" && $3~/^https?:\/\/mirror\.yandex\.ru\/altlinux\/?$/ &&
             $4~/^p11\/branch\/(x86_64|noarch|x86_64-i586)$/ && $5=="classic" {
                 print $1, $2, $3, $4, $5
             }' "$f";
    done | sort -u > "$dir/yandex.list";
    if [[ ! -s $dir/yandex.list ]]; then
        echo 'Причина: не найден источник Яндекса для ALT p11. Проверьте /etc/apt/sources.list.d/.' 1>&2;
        return 1;
    fi;
    awk '{$3="https://ftp.altlinux.org/pub/distributions/ALTLinux"; print}' "$dir/yandex.list" > "$dir/sources.list" || return 1;
    install -d "$dir/lists/partial" "$dir/rpms/partial" "$dir/local/partial" "$dir/yandex/partial" || return 1;
    local -a opts=(-o "Dir::Etc::sourcelist=$dir/sources.list" -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$dir/lists/" -o "Dir::Cache::archives=$dir/rpms/" -o "Dir::Cache::pkgcache=$dir/pkgcache.bin" -o "Dir::Cache::srcpkgcache=$dir/srcpkgcache.bin" -o Acquire::https::Timeout=30 -o Acquire::Retries=1);
    if [[ -z $(find "$lists" -name 'mirror.yandex.ru_altlinux_p11_branch_*_base_pkglist.classic' -cmin -1440 -print -quit) ]]; then
        if timeout -k 5 60 apt-get "${opts[@]}" -o "Dir::Etc::sourcelist=$dir/yandex.list" -o "Dir::State::lists=$dir/yandex/" -o "Dir::Cache::pkgcache=$dir/yandex.bin" -o "Dir::Cache::srcpkgcache=$dir/yandex-src.bin" update > "$dir/index" 2>&1; then
            lists=$dir/yandex;
        fi;
    fi;
    for f in "$lists"/mirror.yandex.ru_altlinux_p11_branch_*_base_*;
    do
        [[ -s $f && -f $f ]] || continue;
        ln -s "$f" "$dir/local/ftp.altlinux.org_pub_distributions_ALTLinux_${f##*ru_altlinux_}" || return 1;
    done;
    local -a local_opts=("${opts[@]}" -o "Dir::State::lists=$dir/local/" -o "Dir::Cache::pkgcache=$dir/local.bin" -o "Dir::Cache::srcpkgcache=$dir/local-src.bin");
    local uri filename size sum;
    if apt-get "${local_opts[@]}" --print-uris -y --download-only --no-remove install "$@" > "$dir/uris" 2> /dev/null; then
        while read -r uri filename size sum; do
            [[ $size =~ ^[0-9]{8,10}$ ]] || continue;
            apt_large_rpm "$dir/rpms" "${uri//\'/}" "$filename" "$size" "$sum" || :;
        done < "$dir/uris";
    fi;
    if timeout -k 5 600 apt-get "${local_opts[@]}" -y --download-only --no-remove install "$@" > "$dir/result" 2>&1; then
        opts=("${local_opts[@]}");
    else
        rc=$?;
        if (( rc != 124 )) && ! grep -Eqi 'certificate verification|could not resolve|no space left|connection timed out' "$dir/result"; then
            phase='обновление списков';
            if timeout -k 5 300 apt-get "${opts[@]}" update >> "$dir/result" 2>&1; then
                phase='загрузка пакетов';
                rc=0;
                timeout -k 5 600 apt-get "${opts[@]}" -y --download-only --no-remove install "$@" >> "$dir/result" 2>&1 || rc=$?;
            else
                rc=$?;
            fi;
        fi;
    fi;
    if (( rc )); then
        tail -n 8 "$dir/result" 1>&2;
        local reason;
        if (( rc == 124 || rc == 137 )); then
            reason='истекло время ожидания';
        else
            if grep -qi 'certificate verification' "$dir/result"; then
                reason='не удалось проверить сертификат. Проверьте время и сертификаты на ВМ';
            else
                if grep -Eqi 'could not resolve|resolving' "$dir/result"; then
                    reason='проверьте DNS для ftp.altlinux.org';
                else
                    if grep -qi 'no space left' "$dir/result"; then
                        reason='не хватает свободного места на ВМ';
                    else
                        reason="ошибка APT, код $rc";
                    fi;
                fi;
            fi;
        fi;
        echo "Причина: ALT p11, $phase — $reason." 1>&2;
        return 1;
    fi;
    if [[ $mode == install ]]; then
        apt-get "${opts[@]}" -y --no-remove install "$@" > /dev/null || { 
            echo 'Причина: RPM скачаны, но APT не смог завершить установку.' 1>&2;
            return 1
        };
        echo 'Установлены с основного HTTPS-репозитория ALT p11.';
    else
        echo 'Загрузка APT: проверено через ALT p11 по HTTPS.';
    fi )
}
g_install_packages () 
{ 
    local output retry='' update_rc=0;
    local -a apt_opts=(-o Acquire::http::Timeout=15 -o Acquire::https::Timeout=15 -o Acquire::Retries=0);
    if output=$(apt-get "${apt_opts[@]}" --no-remove -y install "$@" 2>&1); then
        return 0;
    fi;
    if [[ $output != *mirror.yandex.ru* || $output != *'Wrong method (without TLS)'* ]]; then
        retry=$(timeout --kill-after=5s 45s apt-get "${apt_opts[@]}" update 2>&1) || update_rc=$?;
        if (( update_rc == 0 )); then
            if retry=$(apt-get "${apt_opts[@]}" --no-remove -y install "$@" 2>&1); then
                return 0;
            fi;
        fi;
    fi;
    if [[ $output == *mirror.yandex.ru* || $retry == *mirror.yandex.ru* ]]; then
        if apt_alt_retry install "$@"; then
            return 0;
        fi;
    fi;
    printf '%s\n' "$output" "$retry" 1>&2;
    return 1
}
g_browser_source () 
{ 
    local package;
    for package in yandex-browser-stable yandex.browser;
    do
        if rpm -q "$package" > /dev/null; then
            printf 'Яндекс Браузер: установлен %s\n' "$package" 1>&2;
            BROWSER_SOURCE=$package;
            return;
        fi;
    done;
    for package in yandex-browser-stable yandex.browser;
    do
        if apt-get -s install "$package" > /dev/null 2>&1; then
            printf 'Яндекс Браузер: доступен в APT %s\n' "$package" 1>&2;
            BROWSER_SOURCE=$package;
            return;
        fi;
    done;
    BROWSER_SOURCE=yandex-browser-stable
}
g_write () 
{ 
    local target=$1 mode=$2 temp;
    temp=$(mktemp "${target%/*}/.module2.XXXXXX");
    cat > "$temp";
    if [[ -f $target ]] && cmp -s "$temp" "$target"; then
        chmod "$mode" "$target";
        rm -- "$temp";
        return;
    fi;
    if [[ -f $target && ! -e $target.module2.bak ]]; then
        install -m 0600 -- "$target" "$target.module2.bak";
    fi;
    chmod "$mode" "$temp";
    mv -fT -- "$temp" "$target"
}
g_ad_members () 
{ 
    local actual expected settings;
    actual=$(samba-tool group listmembers "$AD_GROUP" | sed '/^[[:space:]]*$/d' | tr '[:upper:]' '[:lower:]' | sort);
    expected=$(printf '%s\n' "$AD_PREFIX"{1..5} | tr '[:upper:]' '[:lower:]' | sort);
    [[ $actual == "$expected" ]] || g_fail "Состав группы $AD_GROUP отличается от задания: $actual.";
    settings=$(samba-tool domain passwordsettings show);
    printf '%s\nЧлены %s:\n%s\n' "$settings" "$AD_GROUP" "$actual";
    grep -Eq '^Minimum password length:[[:space:]]*8[[:space:]]*$' <<< "$settings" && grep -Eq '^Account lockout threshold( \(attempts\))?:[[:space:]]*5[[:space:]]*$' <<< "$settings" || g_fail 'Политика Samba AD отличается от 8/5.'
}
g_ad_dns_check () 
{ 
    local record answers;
    for record in "_ldap._tcp.dc._msdcs.$AD_DOMAIN" "_kerberos._tcp.$AD_DOMAIN";
    do
        answers=$(dig +time=4 +tries=1 +short @"$AD_DNS" "$record" SRV) || { 
            g_fail "DNS $AD_DNS не ответил на запрос SRV $record.";
            return 1
        };
        [[ -n $answers ]] || { 
            g_fail "На DNS $AD_DNS нет записи SRV $record.";
            return 1
        };
        answers=$(dig +time=4 +tries=1 +short "$record" SRV) || { 
            g_fail "Системный DNS HQ-CLI не ответил на запрос SRV $record.";
            return 1
        };
        [[ -n $answers ]] || { 
            g_fail "Системный DNS HQ-CLI не находит SRV $record.";
            return 1
        };
    done
}
g_ad_dns_config () 
{ 
    local role=$1 dns=$2 iface=${3:-} profile resolver;
    if [[ -z $iface ]]; then
        iface=$(ip -o -4 addr show | awk -v addr="${ADDRESS[$role]}" '{split($4,a,"/"); if(a[1]==addr){print $2; exit}}');
    fi;
    [[ -n $iface ]] || g_fail "Не определён сетевой интерфейс ${NAME[$role]} для настройки DNS.";
    if command -v nmcli > /dev/null && systemctl is-active --quiet NetworkManager; then
        profile=$(nmcli -g GENERAL.CON-UUID device show "$iface");
        [[ -n $profile && $profile != -- ]] || g_fail "На $iface отсутствует активный профиль NetworkManager.";
        nmcli con mod uuid "$profile" ipv4.ignore-auto-dns yes ipv4.dns "$dns" ipv4.dns-search "$AD_DOMAIN" ipv6.ignore-auto-dns yes;
        nmcli device reapply "$iface";
    else
        if [[ -d /etc/net/ifaces/$iface ]]; then
            resolver=$(readlink -f /etc/resolv.conf);
            [[ $resolver == /etc/resolv.conf ]] || g_fail 'Файл /etc/resolv.conf управляется другой службой. Настройте DNS AD через неё.';
            printf 'search %s\nnameserver %s\n' "$AD_DOMAIN" "$dns" | g_write "/etc/net/ifaces/$iface/resolv.conf" 0644;
            printf 'search %s\nnameserver %s\n' "$AD_DOMAIN" "$dns" | g_write /etc/resolv.conf 0644;
        else
            g_fail "Настройте DNS $dns на $iface штатным способом для ${NAME[$role]}.";
        fi;
    fi
}
g_ad_identity () 
{ 
    local base=$1 record uid;
    record=$(getent passwd "$base@$AD_DOMAIN") || g_fail "SSSD не разрешает пользователя $base@$AD_DOMAIN.";
    DOMAIN_USER=${record%%:*};
    IFS=: read -r _ _ uid _ <<< "$record";
    [[ $uid != 0 && $(id -u -- "$DOMAIN_USER") == "$uid" ]] || g_fail "Доменное имя $DOMAIN_USER конфликтует с локальной записью."
}
g_sudo_policy () 
{ 
    printf '%s\n' 'Cmnd_Alias SHELLCMD = /bin/cat, /bin/grep, /usr/bin/id' 'WHEEL_USERS ALL=(ALL:ALL) NOPASSWD: SHELLCMD, !/bin/su'
}
g_sudo_check () 
{ 
    local group gid i listing rules path wheel_gid line;
    g_sudo_policy | while IFS= read -r line; do
        grep -Fxq -- "$line" /etc/sudoers || { 
            g_fail "В /etc/sudoers нет правила: $line";
            return 1
        };
    done;
    group=$(getent group "$AD_GROUP@$AD_DOMAIN") || g_fail "SSSD не разрешает доменную группу $AD_GROUP.";
    IFS=: read -r _ _ gid _ <<< "$group";
    [[ $gid =~ ^[0-9]+$ && $gid != 0 ]] || g_fail "Некорректный GID группы $AD_GROUP.";
    grep -Fxq -- "${group%%:*}:wheel" /etc/role || g_fail "В /etc/role отсутствует ${group%%:*}:wheel.";
    wheel_gid=$(getent group wheel | cut -d: -f3);
    [[ $wheel_gid =~ ^[0-9]+$ ]] || g_fail 'Нет локальной группы wheel.';
    visudo -c || g_fail 'Проверка visudo -c не пройдена. Проверьте права файлов /etc/sudoers.d.';
    for i in {1..5};
    do
        g_ad_identity "$AD_PREFIX$i";
        [[ " $(id -G -- "$DOMAIN_USER") " == *" $gid "* ]] || g_fail "$DOMAIN_USER не входит в доменную группу $AD_GROUP.";
        [[ " $(id -G -- "$DOMAIN_USER") " == *" $wheel_gid "* ]] || g_fail "$DOMAIN_USER не получил роль wheel через $AD_GROUP. Проверьте libnss-role и nsswitch.conf.";
        listing=$(sudo -l -U "$DOMAIN_USER") || g_fail "У $DOMAIN_USER нет доступа к sudo.";
        rules=$(awk '/^[[:space:]]+\(/ {sub(/^[[:space:]]+/, ""); print}' <<< "$listing");
        [[ ${rules//[[:space:]]/} == '(ALL:ALL)NOPASSWD:/bin/cat,/bin/grep,/usr/bin/id,!/bin/su' ]] || g_fail "Проверьте sudo -l -U $DOMAIN_USER. Нужны только cat, grep, id без пароля и запрет su.";
        runuser -u "$DOMAIN_USER" -- sudo -n -k /bin/cat /etc/hostname > /dev/null;
        runuser -u "$DOMAIN_USER" -- sudo -n -k /bin/grep . /etc/hostname > /dev/null;
        [[ $(runuser -u "$DOMAIN_USER" -- sudo -n -k /usr/bin/id -u) == 0 ]] || g_fail "У $DOMAIN_USER не работает sudo id без пароля.";
        for path in /bin/su "$(type -P hostname)";
        do
            if sudo -l -U "$DOMAIN_USER" -- "$path" > /dev/null 2>&1; then
                g_fail "$DOMAIN_USER может запускать $path через sudo.";
            fi;
        done;
        printf '%s: %s\n' "$DOMAIN_USER" "$rules";
    done
}
g_chrony_verify () 
{ 
    local role=$1 sources tracking;
    systemctl is-enabled --quiet chronyd || g_fail 'Автозапуск chronyd выключен.';
    systemctl is-active --quiet chronyd || g_fail 'Служба chronyd не запущена.';
    local attempt limit=20;
    if [[ $role == isp ]]; then
        limit=60;
    fi;
    for ((attempt=1; attempt<=limit; attempt++))
    do
        sources=$(chronyc -n sources);
        if awk '$1=="^*" && $5+0>0 {yes=1} END{exit !yes}' <<< "$sources"; then
            break;
        fi;
        if [[ $role == isp ]] && (( attempt % 5 == 0 && attempt < limit )) && chronyc activity | grep -Eq '^[1-9][0-9]* sources? with unknown address'; then
            chronyc refresh || :;
        fi;
        if (( attempt < limit )); then
            sleep 3;
        fi;
    done;
    chronyc activity;
    if (( attempt > limit )); then
        printf '%s\n' "$sources";
        if [[ $role != isp ]]; then
            g_fail "Chrony не выбрал ISP ${NTPS[$role]}. Проверьте маршрут и UDP/123.";
        else
            if ! timeout 12 getent ahosts "$NTP_UPSTREAM" > /dev/null; then
                g_fail "ISP не получил IP для $NTP_UPSTREAM. Проверьте DNS в /etc/resolv.conf.";
            else
                g_fail "ISP не выбрал внешний сервер $NTP_UPSTREAM. Проверьте chronyc sources и UDP/123.";
            fi;
        fi;
        return 1;
    fi;
    chronyc waitsync 10 1 0 2 || { 
        g_fail 'Источник выбран, но Chrony не подтвердил синхронизацию с точностью до 1 с.';
        return 1
    };
    sources=$(chronyc -n sources);
    tracking=$(chronyc tracking);
    printf '%s\n%s\n' "$sources" "$tracking";
    grep -Eq '^Leap status[[:space:]]*:[[:space:]]*Normal[[:space:]]*$' <<< "$tracking" || g_fail 'Chrony не синхронизирован.';
    if [[ $role == isp ]]; then
        awk '$1=="^*" && $5+0>0 {yes=1} END{exit !yes}' <<< "$sources" || g_fail 'ISP потерял внешний источник времени.';
        grep -Eq '^Stratum[[:space:]]*:[[:space:]]*5[[:space:]]*$' <<< "$tracking" || g_fail 'ISP работает со стратумом, отличным от 5.';
        [[ -n $(ss -H -lun '( sport = :123 )') ]] || g_fail 'Chrony не слушает UDP/123.';
    else
        awk -v upstream="${NTPS[$role]}" '$1=="^*" && $2==upstream && $3==5 && $5+0>0 {yes=1} END{exit !yes}' <<< "$sources" || g_fail "Chrony не выбрал ISP ${NTPS[$role]} со стратумом 5.";
    fi
}
g_dc_provision () 
{ 
    local server=${ADDRESS[br_srv]} fqdn=$DC_HOST.$AD_DOMAIN backup;
    [[ ${#AD_ADMIN_PASSWORD} -ge 8 ]] || g_fail 'Для нового домена задайте сложный пароль Administrator от 8 символов.';
    hostnamectl set-hostname "$fqdn";
    { 
        printf '%s %s %s\n' "$server" "$fqdn" "$DC_HOST";
        awk -v fqdn="$fqdn" -v short="$DC_HOST" '
            NF<2 || $1 ~ /^#/ {print; next}
            {
                line=$1; aliases=0; changed=0
                for(i=2;i<=NF;i++){
                    if ($i ~ /^#/) {for(;i<=NF;i++) line=line " " $i; break}
                    if (tolower($i)==tolower(fqdn) || tolower($i)==short) {changed=1; continue}
                    line=line " " $i; aliases++
                }
                if (!changed) print
                else if (aliases) print line
            }' /etc/hosts
    } | g_write /etc/hosts 0644;
    if [[ -e /etc/samba/smb.conf || -L /etc/samba/smb.conf ]]; then
        backup=$(mktemp /etc/samba/smb.conf.module2.XXXXXX);
        mv -fT -- /etc/samba/smb.conf "$backup";
        printf 'Предыдущий smb.conf сохранён в %s.\n' "$backup";
    fi;
    samba-tool domain provision --realm="${AD_DOMAIN^^}" --domain="$AD_WORKGROUP" --server-role=dc --dns-backend=SAMBA_INTERNAL --use-rfc2307 --host-name="$DC_HOST" --host-ip="$server" --adminpass="$AD_ADMIN_PASSWORD" --option="dns forwarder=$DC_FORWARDER"
}
g_dc_start () 
{ 
    local info;
    if systemctl enable --now samba; then
        for _ in {1..30};
        do
            if info=$(g_dc_query 2> /dev/null); then
                g_dc_check_domain "$info";
                printf '%s\n' "$info";
                return;
            fi;
            sleep 2;
        done;
    fi;
    journalctl -u samba -n 40 --no-pager 1>&2 || :;
    g_fail 'Samba DC не ответил после запуска. Проверьте журнал и конфигурацию DNS.'
}
g_dc_dns () 
{ 
    local response;
    if [[ $(awk '$1=="nameserver" {print $2; exit}' /etc/resolv.conf) != 127.0.0.1 ]]; then
        if command -v resolvconf > /dev/null && [[ -f /etc/resolvconf.conf ]]; then
            { 
                awk '$0 !~ /^[[:space:]]*name_servers=/' /etc/resolvconf.conf;
                printf 'name_servers=127.0.0.1\n'
            } | g_write /etc/resolvconf.conf 0644;
            resolvconf -u;
        fi;
        if [[ $(awk '$1=="nameserver" {print $2; exit}' /etc/resolv.conf) != 127.0.0.1 ]]; then
            g_ad_dns_config br_srv 127.0.0.1;
        fi;
    fi;
    response=$(dig +time=4 +tries=1 +short "_ldap._tcp.dc._msdcs.$AD_DOMAIN" SRV);
    [[ -n $response ]] || g_fail "BR-SRV не разрешает LDAP SRV для $AD_DOMAIN через свой DNS."
}
g_ad_expiry () 
{ 
    local attrs expiry last flags now;
    attrs=$(samba-tool user show "$AD_ADMIN" --attributes=pwdLastSet,msDS-UserPasswordExpiryTimeComputed,userAccountControl);
    expiry=$(awk 'tolower($1)=="msds-userpasswordexpirytimecomputed:" {print $2}' <<< "$attrs");
    last=$(awk '$1=="pwdLastSet:" {print $2}' <<< "$attrs");
    flags=$(awk '$1=="userAccountControl:" {print $2}' <<< "$attrs");
    [[ $expiry =~ ^[0-9]+$ && $last =~ ^[0-9]+$ && $flags =~ ^[0-9]+$ ]] || { 
        g_fail "Samba не вернула срок пароля $AD_ADMIN. Пароль не изменён.";
        return 1
    };
    (( !(flags & 2) )) || { 
        g_fail "Учётная запись $AD_ADMIN отключена.";
        return 1
    };
    now=$(( ($(date +%s) + 11644473600) * 10000000 ));
    AD_EXPIRED=0;
    if (( last == 0 || expiry == 0 )); then
        g_fail "Для $AD_ADMIN требуется обязательная смена пароля. Выполните её в AD.";
        return 1;
    else
        if (( expiry <= now )); then
            AD_EXPIRED=1;
        fi;
    fi
}
g_raid_partition () 
{ 
    local partitions;
    partitions=$(lsblk -lnpo NAME,TYPE /dev/md0 | awk '$2=="part" {print $1}');
    [[ $partitions == /dev/md0p1 ]] || g_fail "На md0 ожидается ровно один раздел md0p1: $partitions";
    RAID_PART=$partitions
}
g_raid_mounted () 
{ 
    local source uuid declared type options;
    g_raid_partition;
    uuid=$(blkid -s UUID -o value "$RAID_PART");
    read -r source type options < <(findmnt -rn --mountpoint /raid -o SOURCE,FSTYPE,OPTIONS);
    [[ $(readlink -f -- "$source") == "$RAID_PART" && $type == ext4 && ,$options, == *,rw,* ]] || g_fail "/raid смонтирован с неожиданными параметрами: $source $type $options.";
    declared=$(findmnt --fstab -rn --mountpoint /raid -o SOURCE,FSTYPE);
    [[ -n $uuid && $declared == "UUID=$uuid ext4" ]] || g_fail 'UUID ext4 в /etc/fstab не совпадает с UUID раздела.';
    findmnt --mountpoint /raid -o SOURCE,FSTYPE,OPTIONS,TARGET
}
g_fstab () 
{ 
    local source=$1 target=$2 type=$3 options=$4 pass=$5 existing;
    existing=$(awk -v target="$target" '$1 !~ /^#/ && $2 == target {print $1}' /etc/fstab);
    [[ -z $existing || $existing == "$source" ]] || g_fail "Конфликт /etc/fstab для $target: $existing.";
    { 
        awk -v target="$target" '$1 ~ /^#/ || $2 != target' /etc/fstab;
        printf '%s %s %s %s 0 %s\n' "$source" "$target" "$type" "$options" "$pass"
    } | g_write /etc/fstab 0644;
    systemctl daemon-reload
}
g_nfs_policy () 
{ 
    local exports;
    systemctl is-enabled --quiet nfs-server;
    systemctl is-active --quiet nfs-server;
    exports=$(exportfs -s);
    awk -v net="$NFS_NET" '
        $1=="/raid/nfs" {
            count++
            if (index($2,net "(")==1 && $2 ~ /[(,]rw[,)]/ && NF==2) correct++
            print
        } END {exit !(count==1 && correct==1)}
    ' <<< "$exports" || g_fail "Экспорт /raid/nfs должен предоставлять rw только сети $NFS_NET."
}
g_compose_port () 
{ 
    docker compose config --format json | python3 -c '
import json
import sys

services = json.load(sys.stdin)["services"]
port = sys.argv[1]
for name, service in services.items():
    if name == "testapp" or service.get("container_name") == "testapp":
        for binding in service.get("ports", []):
            if (str(binding.get("published")) == port
                    and binding.get("protocol", "tcp") == "tcp"
                    and binding.get("host_ip", "0.0.0.0") in ("0.0.0.0", "::", sys.argv[2])):
                print("testapp: опубликован порт", port)
                sys.exit(0)
sys.exit("В compose.yaml нет внешней публикации testapp на порту " + port)
' "$BR_WEB_PORT" "${ADDRESS[br_srv]}"
}
g_apachectl () 
{ 
    if command -v apachectl2 > /dev/null; then
        apachectl2 "$@";
    else
        apachectl "$@";
    fi
}
g_db_state () 
{ 
    local info rows table escaped;
    info=$(MYSQL_PWD="$DB_PASSWORD" mariadb --protocol=socket -u web --batch --skip-column-names webdb -e 'SELECT CURRENT_USER(), DATABASE(); SHOW TABLES;');
    [[ $info == 'web@localhost  webdb
'* ]] || g_fail 'MariaDB: у web@localhost нет доступа к заполненной webdb.';
    printf '%s\n' "$info";
    while IFS= read -r table; do
        escaped=${table//\`/\`\`};
        rows=$(MYSQL_PWD="$DB_PASSWORD" mariadb --protocol=socket -u web --batch --skip-column-names webdb -e "SELECT EXISTS(SELECT 1 FROM \`$escaped\` LIMIT 1);");
        if [[ $rows == 1 ]]; then
            printf 'Данные webdb: таблица %s содержит записи.\n' "$table";
            return;
        fi;
    done <<< "${info#*'
'}";
    g_fail 'В таблицах webdb отсутствуют данные.'
}
g_http () 
{ 
    local url=$1 expected=$2 response page status;
    response=$(curl --noproxy '*' --silent --show-error --retry 2 --retry-delay 2 --max-time 12 --max-filesize 4194304 --write-out '
%{http_code}' "$url") || { 
        g_fail "Нет ответа от $url. Проверьте службу и проброс порта.";
        return 1
    };
    status=${response##*'
'};
    page=${response%'
'*};
    [[ $status == 2[0-9][0-9] ]] || { 
        g_fail "По $url получен HTTP $status вместо успешного ответа.";
        return 1
    };
    [[ -n $page && $page == *'<'*'>'* ]] || { 
        g_fail "По $url не получена HTML-страница.";
        return 1
    };
    if grep -Eiq '<\?php|SQLSTATE|mysqli_sql_exception|Error establishing a database connection|Access denied for user|Fatal error' <<< "$page"; then
        g_fail "По $url получен исходник PHP или ошибка приложения/БД.";
        return 1;
    fi;
    [[ -z $expected || $page == *"$expected"* ]] || { 
        g_fail "По $url отсутствует ожидаемый текст страницы.";
        return 1
    };
    printf 'HTTP %s: %s\n' "$status" "$url"
}
g_logo () 
{ 
    ( local url=$1 file header;
    file=$(mktemp);
    trap 'rm -f -- "$file"' EXIT;
    curl --noproxy '*' --fail --silent --show-error --max-time 12 --max-filesize 4194304 --output "$file" "$url";
    header=$(od -An -tx1 -N8 "$file" | tr -d '[:space:]');
    [[ $header == 89504e470d0a1a0a ]] || g_fail "По $url не получен PNG.";
    printf 'PNG: %s\n' "$url" )
}
g_browser_verify () 
{ 
    local package;
    for package in yandex-browser-stable yandex.browser;
    do
        if rpm -q --quiet "$package"; then
            rpm -q "$package";
            return;
        fi;
    done;
    g_fail 'Пакет Яндекс Браузера отсутствует.'
}

h_console "$@"
