#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
declare -a params=(
    ISP SRV CLI BR N_ISP N_SRV N_CLI
    N_BR DOMAIN WEB APP HQ_IP CLI_IP DNS_IP
    UP_WEB UP_APP SSH_PORT INVENTORY TARGET_S TARGET_C CSV_RENEW
    MEDIA CLIENT_USER
    PDF_DIR WEB_USER stage MARK_WEB MARK_APP
)
declare -- ISP="20001"
declare -- SRV="20005"
declare -- CLI="20006"
declare -- BR="20007"
declare -- N_ISP="isp"
declare -- N_SRV="hq-srv"
declare -- N_CLI="hq-cli"
declare -- N_BR="br-srv"
declare -- DOMAIN="au-team.irpo"
declare -- WEB="web.au-team.irpo"
declare -- APP="docker.au-team.irpo"
declare -- HQ_IP="192.168.100.2"
declare -- CLI_IP="192.168.200.2"
declare -- DNS_IP="auto"
declare -- UP_WEB="172.16.1.2:8080"
declare -- UP_APP="172.16.2.2:8080"
declare -- SSH_PORT="2027"
declare -- INVENTORY="/etc/ansible/hosts"
declare -- TARGET_S="HQ-SRV"
declare -- TARGET_C="HQ-CLI"
declare -- CSV_RENEW="да"
declare -- MEDIA="/dev/sr0"
declare -- CLIENT_USER="user"
declare -- PDF_DIR="/var/spool/cups-pdf"
declare -- WEB_USER="WEB"
declare -- stage="configure"
declare -- MARK_WEB=""
declare -- MARK_APP=""
declare -- WEB_PASS="P@ssw0rd"
guest () 
{ 
    local role=$1 fn=$2;
    shift 2;
    local payload;
    if [[ $stage == configure ]]; then
        local action='' node=N_$role;
        case $fn in 
            import_ad)
                action='Импорт пользователей'
            ;;
            ca | csr | sign | certificate)
                action='Подготовка CA и сертификатов'
            ;;
            proxy)
                action='Настройка HTTPS и веб-аутентификации'
            ;;
            monitor)
                action='Настройка atop'
            ;;
            printing)
                action='Настройка PDF-принтера'
            ;;
            inventory)
                action='Запуск инвентаризации'
            ;;
            jail)
                action='Настройка защиты SSH'
            ;;
        esac;
        if [[ -n $action ]]; then
            printf '%s | %s\n' "${!node}" "$action" 1>&2;
        fi;
    fi;
    payload=$(printf '%s\n' 'set -Eeuo pipefail' 'umask 077' 'export LC_ALL=C'
printf '%s\n' "trap 'echo \"Гостевая команда: строка \$LINENO, код \$?\" >&2' ERR"
declare -p "${params[@]}"
if [[ $fn == proxy || $fn == site || $fn == web_auth ]]; then
    declare -p WEB_PASS;
fi
declare -f media packages import_ad
case $fn in 
    ready_packages)
        declare -f apt_large_rpm apt_alt_retry apt_cached apt_check_packages
    ;;
    install_pkgs)
        declare -f apt_large_rpm apt_alt_retry apt_cached apt_install_missing
    ;;
    ans_check | inventory | check_play)
        declare -f ans_targets ans_plan ans_run yaml_results
    ;;
esac
declare -f "$fn"
printf '%s ' "$fn"; printf ' %q' "$role" "$@"; printf '\n') || return 1;
    local result;
    local -a runner=(/bin/bash -s);
    if [[ $fn =~ ^(ans_check|inventory|check_play)$ ]]; then
        runner=(/usr/bin/unshare --mount --propagation private /bin/bash -s);
    fi;
    result=$(qm guest exec "${!role}" --timeout 1800 --pass-stdin 1 -- "${runner[@]}" <<< "$payload") || return 1;
    perl -MJSON::PP -MEncode -0777 -ne '
        binmode STDOUT, ":encoding(UTF-8)"; binmode STDERR, ":encoding(UTF-8)";
        my $j=decode_json($_);
        sub guest_text {
            my $s=shift // ""; my $bytes=$s;
            if ($s =~ /[^\x00-\x7f]/ && utf8::downgrade($bytes,1)) {
                my $decoded=eval { Encode::decode("UTF-8",$bytes,Encode::FB_CROAK) };
                return $decoded unless $@;
            }            return $s;
        }
        print STDERR guest_text($j->{"err-data"});
        die "QGA: incomplete result, pid=".($j->{pid}//"?")."\n" unless $j->{exited} && defined $j->{exitcode} && !$j->{signal} && !$j->{"err-truncated"} && !$j->{"out-truncated"};
        print guest_text($j->{"out-data"}); exit $j->{exitcode}' <<< "$result"
}
packages () 
{ 
    case $1 in 
        ISP)
            echo 'nginx openssl curl'
        ;;
        SRV)
            echo 'openssl atop cups cups-pdf fail2ban python3-module-systemd iptables'
        ;;
        CLI)
            echo 'cups alterator-printers system-config-printer curl openssl ca-certificates bind-utils krb5-kinit sssd-tools'
        ;;
        BR)
            echo 'python3 samba-dc ansible-core'
        ;;
    esac
}
root_space () 
{ 
    local free;
    free=$(df -Pm / | awk 'END{print $4}') || return 1;
    [[ $free =~ ^[0-9]+$ ]] || return 1;
    if (( free < 256 )); then
        echo 'Что сделать: освободите не менее 256 МиБ на корневой файловой системе.';
        return 1;
    fi
}
media () 
{ 
    if [[ -d $MEDIA ]]; then
        root=$MEDIA;
    else
        root=$(mktemp -d);
        trap 'umount "$root" && rmdir "$root"' EXIT;
        mount -o ro,nosuid,nodev "$MEDIA" "$root";
    fi;
    csv=$(find "$root" -maxdepth 1 -iname users.csv -type f -print -quit);
    [[ -s $csv && -s $root/import.sh ]];
    shopt -s nullglob;
    local choices=("$root"/playbook/*.yml "$root"/playbook/*.yaml);
    if [[ -s $root/playbook/get_hostname_address.yml ]]; then
        play=$root/playbook/get_hostname_address.yml;
    else
        if (( ${#choices[@]} == 1 )); then
            play=${choices[0]};
        else
            echo 'Что сделать: проверьте playbook/get_hostname_address.yml на ISO для BR-SRV.' 1>&2;
            return 1;
        fi;
    fi
}
ready_media () 
{ 
    media;
    bash -n "$root/import.sh";
    echo "ISO: $csv, $play"
}
probe () 
{ 
    local n=N_$1 actual;
    actual=$(hostname -s);
    [[ ${actual,,} == "${!n,,}" ]]
}
identity () 
{ 
    local addresses resolvers srv answer;
    case $1 in 
        SRV)
            ip -o -4 addr show | awk '{print $4}' | cut -d/ -f1 | grep -Fx "$HQ_IP";
            sshd -T | grep -Fx "port $SSH_PORT"
        ;;
        CLI)
            addresses=$(ip -o -4 addr show | awk '{print $4}' | cut -d/ -f1) || return 1;
            if ! grep -Fxq -- "$CLI_IP" <<< "$addresses"; then
                printf 'Что сделать: проверьте IPv4 HQ-CLI. В параметре CLI_IP указан %s.\n' "$CLI_IP" 1>&2;
                return 1;
            fi;
            if ! id "$CLIENT_USER" > /dev/null 2>&1; then
                printf 'Что сделать: укажите существующего пользователя печати HQ-CLI. Сейчас указан %s.\n' "$CLIENT_USER" 1>&2;
                return 1;
            fi;
            resolvers=$(awk '$1 == "nameserver" {print $2}' /etc/resolv.conf) || return 1;
            if [[ $DNS_IP != auto ]] && ! grep -Fxq -- "$DNS_IP" <<< "$resolvers"; then
                printf 'Что сделать: сверьте параметр DNS_IP для HQ-CLI. Ожидался %s, на ВМ указан %s.\n' "$DNS_IP" "${resolvers//'
'/, }" 1>&2;
                return 1;
            fi;
            for srv in "_ldap._tcp.dc._msdcs.$DOMAIN" "_kerberos._tcp.$DOMAIN";
            do
                if ! command -v dig > /dev/null && command -v net > /dev/null; then
                    net ads lookup > /dev/null || { 
                        echo "Что сделать: проверьте DNS домена $DOMAIN на HQ-CLI." 1>&2;
                        return 1
                    };
                    break;
                fi;
                if ! answer=$(dig +short +time=3 +tries=3 "$srv." SRV) || ! awk 'NF==4 && $3>0 && $4!="." {ok=1} END{exit !ok}' <<< "$answer"; then
                    printf 'Что сделать: проверьте SRV-запись %s через DNS HQ-CLI (%s) и наличие dig (bind-utils).\n' "$srv" "${resolvers//'
'/, }" 1>&2;
                    return 1;
                fi;
            done;
            if command -v net > /dev/null && net ads info 2> /dev/null | awk -v domain="$DOMAIN" '$1=="Realm:" && tolower($2)==tolower(domain) {ok=1} END{exit !ok}' && net ads testjoin; then
                return 0;
            fi;
            if command -v adcli > /dev/null && adcli testjoin --domain="$DOMAIN"; then
                return 0;
            fi;
            printf 'Что сделать: проверьте членство HQ-CLI в домене %s в модуле 2.\n' "$DOMAIN" 1>&2;
            return 1
        ;;
        BR)
            local report actual;
            report=$(samba-tool domain info 127.0.0.1) || { 
                echo 'Что сделать: проверьте службу Samba на BR-SRV и вывод samba-tool domain info 127.0.0.1.' 1>&2;
                return 1
            };
            actual=$(awk -F: 'tolower($1) ~ /^[[:space:]]*domain[[:space:]]*$/ {gsub(/[[:space:]]/,"",$2); print $2}' <<< "$report") || return 1;
            [[ -n $actual && ${actual,,} == "${DOMAIN,,}" ]] || { 
                printf 'Что сделать: сверьте домен BR-SRV (%s) с параметром DOMAIN (%s).\n' "${actual:-не определён}" "$DOMAIN" 1>&2;
                return 1
            }
        ;;
    esac
}
clock_check () 
{ 
    if command -v chronyc > /dev/null; then
        if ! systemctl is-active --quiet chronyd && ! systemctl is-active --quiet chrony; then
            echo 'Что сделать: проверьте службу chronyd и настройку времени в пункте 4 модуля 2.' 1>&2;
            return 1;
        fi;
        if chronyc waitsync 3 0 0 2; then
            return 0;
        fi;
        chronyc -n sources 1>&2 || :;
    else
        if [[ $(timedatectl show -p NTPSynchronized --value) == yes ]]; then
            return 0;
        fi;
    fi;
    echo 'Что сделать: проверьте chronyc tracking и источник времени на ISP.' 1>&2;
    return 1
}
upstream () 
{ 
    local code;
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 -H "Host: $2" "http://$3/") || { 
        echo "Что сделать: с ISP проверьте доступ к $3 и проброс порта в пункте 8 модуля 2." 1>&2;
        return 1
    };
    case $code in 
        2??)
            return 0
        ;;
        403)
            echo "Что сделать: $3 вернул HTTP 403. Проверьте права на каталог сайта и доступ к индексной странице на сервере приложения." 1>&2
        ;;
        *)
            echo "Что сделать: $3 вернул HTTP $code. Проверьте приложение $2 и правила проброса на маршрутизаторе." 1>&2
        ;;
    esac;
    return 1
}
dns_check () 
{ 
    getent ahostsv4 "$WEB";
    getent ahostsv4 "$APP"
}
ans_targets () 
{ 
    export LC_ALL=C.UTF-8 LANG=C.UTF-8 ANSIBLE_NOCOLOR=1 ANSIBLE_STDOUT_CALLBACK=default;
    export ANSIBLE_SSH_RETRIES=2;
    cd /etc/ansible;
    targets=$(timeout 45 ansible-inventory -i "$INVENTORY" --list | python3 -c '
import json, re, sys, ipaddress
try:
    hosts = json.load(sys.stdin)["_meta"]["hostvars"]
except (ValueError, KeyError):
    sys.exit("Что сделать: проверьте ansible-inventory --list на BR-SRV и локаль C.UTF-8.")
def resolve(name, ip):
    matches = [h for h in hosts if h.lower() == name.lower()]
    if not matches:
        matches = [h for h,v in hosts.items() if v.get("ansible_host",h) == ip]
    if len(matches) != 1:
        sys.exit(f"Что сделать: укажите один узел {name} ({ip}) в инвентаре Ansible.")
    h = matches[0]
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]*",h) or h.lower() in ("all","ungrouped","localhost"):
        sys.exit("Что сделать: проверьте имя узла в инвентаре Ansible.")
    addr = hosts[h].get("ansible_host",h)
    try:
        addr = str(ipaddress.ip_address(addr))
    except ValueError:
        import socket
        try: addr = socket.gethostbyname(addr)
        except OSError: sys.exit(f"Что сделать: укажите ansible_host={ip} для {h}.")
    if addr != ip:
        sys.exit(f"Что сделать: сверьте ansible_host для {h}. Ожидается {ip}, получен {addr}.")
    return h
a,b = resolve(*sys.argv[1:3]),resolve(*sys.argv[3:5])
if a == b or sys.argv[2] == sys.argv[4]:
    sys.exit("Что сделать: проверьте, что HQ-SRV и HQ-CLI имеют разные имена и адреса.")
print(a+","+b)
' "$TARGET_S" "$HQ_IP" "$TARGET_C" "$CLI_IP")
}
ans_plan () 
{ 
    media;
    ans_targets;
    dest=/etc/ansible/${play##*/};
    rendered=$(mktemp --suffix=.yml);
    trap 'rm -f -- "$rendered"; if [[ $root != "$MEDIA" ]]; then umount "$root" && rmdir "$root"; fi' EXIT;
    python3 - "$play" "$targets" > "$rendered" <<'PY'
import re, sys, yaml
src = open(sys.argv[1], encoding="utf-8").read()
doc = yaml.safe_load(src)
if not isinstance(doc,list) or len(doc)!=1 or "hosts" not in doc[0]:
    sys.exit("Что сделать: проверьте плейбук на ISO. Ожидается один блок hosts.")
out,n = re.subn(r"(?m)^([ \t]+hosts:[ \t]*)[^\n]+$", lambda m:m[1]+sys.argv[2], src)
doc[0]["hosts"] = sys.argv[2]
if n!=1 or yaml.safe_load(out)!=doc:
    sys.exit("Что сделать: проверьте поле hosts в плейбуке инвентаризации на ISO.")
sys.stdout.write(out)
PY

    local output t;
    output=$(timeout 60 ansible-playbook -i "$INVENTORY" --limit "$targets" --list-hosts "$rendered");
    for t in "${targets%,*}" "${targets#*,}";
    do
        if ! awk -v t="$t" 'NF==1 && $1==t{ok=1} END{exit !ok}' <<< "$output"; then
            echo "Что сделать: проверьте выбор узла $t в плейбуке Ansible." 1>&2;
            return 1;
        fi;
    done;
    printf '[OK] Плейбук %s · узлы %s\n' "${play##*/}" "$targets"
}
ans_check () 
{ 
    ans_plan;
    local attempt;
    for attempt in 1 2 3;
    do
        if timeout 90 ansible -i "$INVENTORY" "$targets" -m ansible.builtin.ping; then
            return 0;
        fi;
        if (( attempt < 3 )); then
            sleep 3;
        fi;
    done;
    echo "Что сделать: на BR-SRV проверьте SSH и Python командой ansible -i $INVENTORY $targets -m ping." 1>&2;
    return 1
}
ans_run () 
{ 
    local output t;
    if ! output=$(timeout 180 ansible-playbook -i "$INVENTORY" --limit "$targets" "$dest"); then
        echo "Что сделать: на BR-SRV проверьте ansible-playbook -i $INVENTORY --limit $targets $dest." 1>&2;
        return 1;
    fi;
    yaml_results
}
check () 
{ 
    local title=$1 role=$2;
    shift 2;
    local name=N_$role output status advice;
    if [[ ${grouped:-0} == 1 ]]; then
        printf '  %s ... ' "$title";
    else
        printf '  %s · %s ... ' "${!name^^}" "$title";
    fi;
    if output=$("$@" 2>&1); then
        status=0;
    else
        status=$?;
    fi;
    if (( status == 0 )); then
        if [[ ${grouped:-0} == 1 ]]; then
            passed=$((passed+1));
            printf '%sГОТОВО%s\n' "$green" "$reset";
        else
            echo 'ОК';
        fi;
        if [[ $stage == configure || $1 == test_import_login || $1 == import_homes || ${3:-} == ans_check || ${3:-} == check_play ]]; then
            grep -E '^\[(ВРУЧНУЮ|OK)\]' <<< "$output" || :;
        fi;
        return 0;
    fi;
    if [[ ${3:-} == samples && $status == 75 && $output == *'До второй записи atop'* ]]; then
        atop_wait=1;
        printf 'ОЖИДАНИЕ\n    %s\n' "$(grep '^До второй записи atop' <<< "$output")";
        return 0;
    fi;
    errors=$((errors+1));
    case $output in 
        *'Что сделать:'*)
            advice=$(sed -n 's/^Что сделать: //p' <<< "$output" | sort -u | awk '{print (NR > 1 ? "\n    " : "") $0}')
        ;;
        *'Failed to connect'* | *'Could not connect to server'*)
            advice='Соединение отклонено или недоступно. Проверьте службу приложения, порт и проброс на маршрутизаторе.'
        ;;
        *'adcli:'* | *'Join to domain is not valid'*)
            advice="Проверьте DNS контроллера и членство HQ-CLI в домене $DOMAIN."
        ;;
        *'ansible: command not found'*)
            advice='На BR-SRV отсутствует команда ansible. Установите Ansible и проверьте inventory.'
        ;;
        *'Отсутствует '*)
            advice=$(printf '%s\n' "$output" | awk '/Отсутствует / {print; exit}')
        ;;
        *'command not found'*)
            advice=$(printf '%s\n' "$output" | awk -F': ' '/command not found/ {print "Команда недоступна: " $(NF-1); exit}')
        ;;
        *'Нет двух последовательных записей'*)
            advice='Проверьте службу atop и повторите после двух записей с интервалом 420 секунд.'
        ;;
        *)
            advice=$(printf '%s\n' "$output" | awk 'NF && !/Гостевая команда: строка/ {msg=$0} END {print msg}');
            advice=${advice:-Проверка завершилась с кодом $status.}
        ;;
    esac;
    if [[ ${grouped:-0} == 1 ]]; then
        printf '%sОШИБКА%s\n' "$red" "$reset";
        problems+=("${!name} — $title" "$advice");
    else
        printf 'ОШИБКА\n    %s\n' "$advice";
    fi
}
vm_access () 
{ 
    local role=$1 state;
    state=$(qm status "${!role}") || { 
        echo 'Проверьте VMID на этом хосте Proxmox.';
        return 1
    };
    [[ $state == 'status: running' ]] || { 
        echo "Запустите ВМ. Текущее состояние: $state";
        return 1
    };
    qm agent "${!role}" ping || { 
        echo 'Проверьте службу QEMU Guest Agent и её подключение в параметрах ВМ.';
        return 1
    };
    guest "$role" probe || { 
        echo 'Проверьте выполнение команд через Guest Agent и имя гостевой машины.';
        return 1
    }
}
preflight () 
{ 
    local r n before i grouped=1 passed=0 skipped=0;
    local green='' red='' yellow='' reset='';
    local -a problems=() available=();
    if [[ -t 1 && -z ${NO_COLOR+x} && ${TERM:-} != dumb ]]; then
        green='^[[32m';
        red='^[[1;31m';
        yellow='^[[33m';
        reset='^[[0m';
    fi;
    echo 'Проверяем, можно ли начать настройку задания 3.';
    printf '\n── Связь с ВМ ──\n';
    for r in ISP SRV CLI BR;
    do
        n=N_$r;
        before=$errors;
        check "${!n} · доступ к ВМ (VMID ${!r})" "$r" vm_access "$r";
        if (( errors > before )); then
            printf '  %sОстальные проверки этого узла пропущены.%s\n' "$yellow" "$reset";
            skipped=$((skipped+1));
            continue;
        fi;
        available+=("$r");
    done;
    for r in "${available[@]}";
    do
        n=N_$r;
        printf '\n── %s · VMID %s ──\n' "${!n}" "${!r}";
        check 'Свободное место' "$r" guest "$r" root_space;
        check 'Синхронизация времени' "$r" guest "$r" clock_check;
        case $r in 
            ISP)
                if [[ $stage == preflight ]]; then
                    check "Приложение $WEB на $UP_WEB" ISP guest ISP upstream "$WEB" "$UP_WEB";
                    check "Приложение $APP на $UP_APP" ISP guest ISP upstream "$APP" "$UP_APP";
                fi
            ;;
            BR)
                if [[ $stage == preflight ]]; then
                    check 'Samba AD' BR guest BR identity;
                    check 'Содержимое Additional.iso' BR guest BR ready_media;
                    check 'Список пользователей CSV для импорта в домен' BR guest BR import_ad plan;
                    check 'Управление HQ-SRV и HQ-CLI через Ansible' BR guest BR ans_check;
                fi
            ;;
            SRV | CLI)
                local identity_title="IP-адрес и порт SSH $SSH_PORT";
                [[ $r == SRV ]] || identity_title="IP-адрес, DNS и членство в домене $DOMAIN";
                check "$identity_title" "$r" guest "$r" identity;
                if [[ $r == CLI ]]; then
                    check 'Разрешение имён обоих сайтов через DNS' CLI guest CLI dns_check;
                fi
            ;;
        esac;
    done;
    printf '\n── Результат проверки ──\nПроверок пройдено: %d. С ошибками: %d.\n' "$passed" "$errors";
    if (( skipped )); then
        printf 'Узлов с пропущенными проверками: %d.\n' "$skipped";
    fi;
    if (( errors )); then
        printf '%sНастройка заблокирована.%s Что исправить:\n' "$red" "$reset";
        for ((i=0; i<${#problems[@]}; i+=2))
        do
            printf '  %d. %s\n     %s\n' "$((i/2+1))" "${problems[i]}" "${problems[i+1]}";
        done;
        echo 'После исправлений повторите проверку готовности.';
        return 1;
    fi;
    printf '%sСтенд готов к настройке.%s\n' "$green" "$reset";
    if [[ $stage == preflight ]]; then
        echo 'Следующий шаг: настройка.';
    fi
}
import_ad () 
{ 
    media;
    python3 - "$csv" "$root/import.sh" "$DOMAIN" "$2" "$CSV_RENEW" <<'PY'
import os, csv, io, pathlib, re, shlex, subprocess, sys, tempfile
from samba.auth import system_session
from samba.param import LoadParm
from samba.samdb import SamDB
import ldb

import time
src, script, domain, mode, renew = sys.argv[1:]
lp = LoadParm()
lp.load_default()
db = SamDB(session_info=system_session(), lp=lp)
base = str(db.domain_dn())
if base.lower() != ",".join("dc="+x for x in domain.lower().split(".")):
    sys.exit("Домен Samba отличается от параметров")
data = pathlib.Path(src).read_text(encoding="utf-8-sig")
rows = list(csv.reader(io.StringIO(data), delimiter=";"))
if not rows or rows[0][0].strip() != "First Name" or len(rows)<2:
    sys.exit("Неизвестный формат users.csv")
attrs = ["givenName","sn","title","telephoneNumber",None,"streetAddress","postalCode","l","co"]
pending, seen, expired = [], set(), []
def needs_renewal(u,login):
    try:
        flags,last,until = (int(str(u[k][0])) for k in ("userAccountControl","pwdLastSet","msDS-UserPasswordExpiryTimeComputed"))
    except (KeyError, ValueError, TypeError):
        sys.exit(f"Проверьте срок действия пароля {login} в Samba AD.")
    if "msDS-User-Account-Control-Computed" in u and int(str(u["msDS-User-Account-Control-Computed"][0])) & 16:
        sys.exit(f"Что сделать: учётная запись {login} заблокирована. Проверьте блокировку на BR-SRV.")
    if flags & 2 or last == 0 or until == 0:
        sys.exit(f"Проверьте блокировку или обязательную смену пароля {login} в Samba AD.")
    return until <= int(time.time()+11644473600)*10000000
def find(login):
    return db.search(base=base, expression="(sAMAccountName="+ldb.binary_encode(login)+")",
                     attrs=[k for k in attrs if k]+["userAccountControl","pwdLastSet","msDS-UserPasswordExpiryTimeComputed","lockoutTime","msDS-User-Account-Control-Computed","badPwdCount"])
logins={}
def account(row):
    return logins[tuple(row[:2])]
for i,row in enumerate(rows[1:],2):
    if len(row)!=10 or any(c in v for v in row for c in "\x00\n\r;") or not all(row[j] for j in (0,1,4,9)):
        sys.exit(f"Проверьте поля и пароль CSV, строка {i}")
    full=(row[0]+"."+row[1]).lower()
    login=(row[0][0]+"."+row[1]).lower()
    if not re.fullmatch(r"[a-z0-9][.][a-z0-9_.-]{1,18}",login):
        sys.exit(f"Недопустимый короткий логин CSV, строка {i}")
    # Не создаём дубликат при обновлении прежнего стенда.
    if full != login and find(full):
        if find(login): sys.exit(f"В AD одновременно есть {full} и {login}. Проверьте обе записи.")
        login=full
    logins[tuple(row[:2])]=login
    if login in seen: sys.exit(f"Повтор имени в CSV, строка {i}")
    seen.add(login)
    dn=ldb.Dn(db, base)
    parent=ldb.Dn(db, "OU=X")
    parent.set_component(0,"OU",row[4])
    dn.add_child(parent)
    users=find(login)
    if users:
        u=users[0]
        if u.dn.parent()!=dn or any(str(u.get(k,[""])[0].decode() if k in u else "")!=v
                                     for k,v in zip(attrs,row) if k and v):
            sys.exit(f"Конфликт атрибутов AD, строка {i}, {login}")
        if needs_renewal(u,login) or (mode=="apply" and renew=="все"):
            if mode in ("sample","verify","logins") or renew not in ("да","все"):
                sys.exit(f"Что сделать: обновите просроченный пароль {login} на BR-SRV.")
            expired.append((login,row[9]))
    elif mode in ("sample","verify","logins"): sys.exit(f"Отсутствует {login}")
    else: pending.append(row)
if mode=="logins":
    print("\n".join(sorted(seen)))
    sys.exit(0)
if mode=="sample":
    login=account(rows[1])
    if not re.fullmatch(r"[a-z0-9][a-z0-9_.-]*",login) or not find(login):
        sys.exit("Проверьте логин первой записи CSV.")
    if int(str(find(login)[0]["badPwdCount"][0])) > 0:
        sys.exit(f"Что сделать: проверьте пароль {login} вручную. После ошибки входа автоматический повтор отключён во избежание блокировки.")
    print(login+";"+rows[1][9])
    sys.exit(0)
if mode=="plan":
    print("Строк CSV:",len(seen),"предстоит создать:",len(pending))
    sys.exit(0)
if mode=="apply":
    for login,password in expired:
        result=subprocess.run(["samba-tool","user","setpassword",login],input=(password+"\n")*2,
                              text=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if result.returncode or needs_renewal(find(login)[0],login):
            sys.exit(f"Что сделать: проверьте политику паролей Samba и запись {login} в users.csv.")
    if expired: print("[OK] Обновлены пароли из CSV:",len(expired))
if pending:
    content=pathlib.Path(script).read_text()
    required=['samba-tool ou add OU="$ou",DC=au-team,DC=irpo;',
              'samba-tool user add "$username" P@ssw0rd1', '--userou="OU=$ou"']
    if not all(content.count(s)==1 for s in required):
        sys.exit("Версия import.sh отличается от проверенного ISO. Сверьте схему импорта.")
    if any(not re.fullmatch(r"[\w .-]+",r[4]) for r in pending):
        sys.exit("Название OU требует экранирования в import.sh")
    content=content.replace(required[1], 'samba-tool user add "$username" "$MODULE3_CSV_PASSWORD"')
    # Владельца логина определяем один раз. ФИО в CSV остаётся полным.
    match=re.findall(r'(?m)^[ \t]*username=.*$',content)
    if len(match)!=1: sys.exit("Проверьте формирование username в import.sh на ISO")
    content=content.replace(match[0],'    username="$IMPORT_LOGIN"')
    # samba-tool получает только поддерживаемые флаги, остальные поля — через SamDB.
    with tempfile.TemporaryDirectory() as d:
        path=pathlib.Path(d)/"users.csv"
        # OU создаём один раз, с корректным DN и проверкой наличия.
        start=content.index("awk -F")
        end=content.index("# Create Users",start)
        for ou in sorted({r[4] for r in pending}):
            oudn="OU="+ou+","+base
            matches=db.search(base=base,expression="(ou="+ldb.binary_encode(ou)+")",attrs=["dn"])
            if not any(o.dn == ldb.Dn(db,oudn) for o in matches):
                subprocess.run(["samba-tool","ou","add",oudn],check=True)
        content=content[:start]+content[end:]
        # Завершаем при первом сбое, не публикуем диагностические строки с паролями.
        for r in pending:
            with path.open("w") as f:
                w=csv.writer(f,delimiter=";",lineterminator="\n",quoting=csv.QUOTE_NONE,quotechar=None)
                w.writerow(rows[0]); w.writerow(r)
            # Передаём десятое поле без повторного разбора пароля циклом read из import.sh.
            program="readonly MODULE3_CSV_PASSWORD="+shlex.quote(r[9])+"\n"+content
            p=subprocess.run(["bash","-eu","-s","--",str(path)],input=program,text=True,env=dict(os.environ,IMPORT_LOGIN=account(r)),
                             stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            login=account(r)
            if p.returncode: sys.exit("Ошибка import.sh для "+login+" (проверьте политику паролей)")
            msg=ldb.Message(); msg.dn=find(login)[0].dn
            for key,val in zip(attrs[5:],r[5:9]):
                if val: msg[key]=ldb.MessageElement(val,ldb.FLAG_MOD_REPLACE,key)
            if len(msg): db.modify(msg)
print("Строк CSV:",len(seen),"создано:",len(pending))
PY

}
import_homes () 
{ 
    local logins;
    logins=$(guest BR import_ad logins) || return 1;
    [[ -n $logins ]] || return 1;
    guest CLI user_homes "$1" "$logins"
}
user_homes () 
{ 
    python3 - "$DOMAIN" "$2" "$3" <<'PY'
import os, pathlib, pwd, re, subprocess, sys
domain,mode,names=sys.argv[1:]
parent=pathlib.Path("/home")/domain.upper()
def fail(reason):
    sys.exit("Что сделать: "+reason)
for base in (parent.parent,parent):
    if base.is_symlink() or (base.exists() and (not base.is_dir() or base.stat().st_uid or base.stat().st_mode & 0o022)):
        fail(f"Проверьте владельца и права {base}.")
if mode=="apply":
    if not parent.exists():
        parent.mkdir(mode=0o755)
        parent.chmod(0o755)
count=0
for name in names.splitlines():
    if not re.fullmatch(r"[a-z0-9][a-z0-9_.-]*",name):
        fail("Проверьте формат доменного имени из CSV.")
    try:
        user=pwd.getpwnam(name+"@"+domain)
        short=pwd.getpwnam(name)
    except KeyError:
        fail(f"SSSD не видит {name}${domain}. Проверьте getent passwd и службу sssd.")
    home=parent/name
    if not user.pw_uid or user.pw_uid!=short.pw_uid or user.pw_dir!=str(home) or short.pw_dir!=user.pw_dir or home.is_symlink():
        fail(f"Проверьте UID и путь домашней папки {name}.")
    if mode=="apply" and not home.exists():
        subprocess.run(["/usr/sbin/mkhomedir_helper",name,"0077","/etc/skel"],check=True)
    if not home.is_dir() or home.stat().st_uid!=user.pw_uid or home.stat().st_mode & 0o700 != 0o700:
        fail(f"Проверьте домашний каталог {home} и повторите настройку.")
    count+=1
print("[OK] Домашние каталоги пользователей из CSV:",count)
PY

}
test_import_login () 
{ 
    local sample login;
    sample=$(guest BR import_ad sample) || return 1;
    [[ $sample != *'
'* && $sample == *';'?* ]] || return 1;
    login=${sample%%;*};
    guest CLI login_check "$login" "${sample#*;}" || return 1
}
login_check () 
{ 
    local login=$2 result;
    getent passwd "$login@$DOMAIN" > /dev/null || { 
        echo "Что сделать: HQ-CLI не видит $login@$DOMAIN. Проверьте SSSD и DNS.";
        return 1
    };
    if ! KRB5CCNAME=MEMORY:module3 timeout 15 kinit "$login@${DOMAIN^^}" <<< "$3" > /dev/null 2>&1; then
        echo "Что сделать: Kerberos не подтвердил вход $login. Сверьте пароль первой строки CSV, время и состояние учётной записи.";
        return 1;
    fi;
    result=$(LC_ALL=C sssctl user-checks -a acct -s lightdm "$login@$DOMAIN" 2>&1) || :;
    grep -Fq 'pam_acct_mgmt: Success' <<< "$result" || { 
        echo "Что сделать: PAM не подтвердил доступ $login к LightDM. Проверьте sssctl user-checks -a acct -s lightdm $login.";
        return 1
    };
    printf '[OK] Для входа выберите «Другой пользователь» и введите %s@%s. Пароль — из столбца Password в Users.csv.\n' "$login" "$DOMAIN"
}
install_pkgs () 
{ 
    local -a required=();
    read -r -a required <<< "$(packages "$1")";
    apt_install_missing "${required[@]}"
}
ca () 
{ 
    install -d -m 700 /var/lib/module3-ca;
    cd /var/lib/module3-ca;
    if [[ ! -e ca.key && ! -e ca.crt ]]; then
        openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 -subj "/CN=$DOMAIN Module 3 CA" -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout ca.key -out ca.crt;
    fi;
    openssl x509 -in ca.crt -checkend 2592000 -noout 1>&2;
    cat ca.crt
}
csr () 
{ 
    install -d -m 700 /etc/nginx/module3;
    cd /etc/nginx/module3;
    [[ -s $2.key ]] || openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$2.key";
    openssl req -new -key "$2.key" -subj "/CN=$2"
}
sign () 
{ 
    cd /var/lib/module3-ca;
    local extensions;
    extensions=$(mktemp ./extensions.XXXXXXXX) || return 1;
    trap "rm -f -- $(printf %q "$extensions")" EXIT;
    printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$2" > "$extensions" || return 1;
    openssl x509 -req -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 -sha256 -extfile "$extensions" <<< "$3"
}
certificate () 
{ 
    local path;
    if [[ $1 == CLI ]]; then
        path=/etc/pki/ca-trust/source/anchors/module3.crt;
    else
        path=/etc/nginx/module3/$2.crt;
    fi;
    install -d "$(dirname "$path")";
    printf '%s\n' "$3" > "$path.new";
    openssl x509 -in "$path.new" -noout;
    chmod 644 "$path.new";
    mv -f "$path.new" "$path";
    if [[ $1 == CLI ]]; then
        update-ca-trust;
    fi
}
proxy () 
{ 
    local dir=/etc/nginx/sites-enabled.d f host target auth rewrite;
    [[ -d $dir ]] || dir=/etc/nginx/conf.d;
    [[ -d $dir ]];
    f=$dir/module3.conf;
    local hash worker group user_line build auth_tmp opt;
    user_line=$(nginx -T 2> /dev/null | awk '$1=="user" && !seen++ {sub(/;.*/, ""); print $2, $3}');
    read -r worker group <<< "$user_line";
    if [[ -z $worker ]]; then
        build=$(nginx -V 2>&1);
        while IFS= read -r opt; do
            case $opt in 
                --user=*)
                    worker=${opt#*=}
                ;;
                --group=*)
                    group=${opt#*=}
                ;;
            esac;
        done < <(tr ' ' '\n' <<< "$build");
        worker=${worker:-nobody};
    fi;
    if [[ -z $group ]]; then
        group=$(id -gn "$worker");
    fi;
    if [[ -z $group ]] || ! id "$worker" > /dev/null || ! getent group "$group" > /dev/null; then
        echo 'Что сделать: проверьте пользователя и группу Nginx на ISP (nginx -T и nginx -V).';
        return 1;
    fi;
    hash=$(openssl passwd -apr1 -stdin <<< "$WEB_PASS");
    auth_tmp=$(mktemp /etc/nginx/.module3.htpasswd.XXXXXXXX);
    if ! { 
        printf '%s:%s\n' "$WEB_USER" "$hash" > "$auth_tmp" && chgrp "$group" "$auth_tmp" && chmod 640 "$auth_tmp" && mv -fT "$auth_tmp" /etc/nginx/module3.htpasswd
    }; then
        rm -f -- "$auth_tmp";
        echo 'Что сделать: проверьте группу и права файла авторизации Nginx на ISP.';
        return 1;
    fi;
    : > "$f.new";
    for host in "$WEB" "$APP";
    do
        if [[ $host == "$WEB" ]]; then
            target=$UP_WEB;
            auth='auth_basic "Module 3"; auth_basic_user_file /etc/nginx/module3.htpasswd;';
            rewrite='';
        else
            target=$UP_APP;
            auth='';
            rewrite="proxy_set_header Accept-Encoding \"\";
        sub_filter_once off;
        sub_filter 'http://$APP/' 'https://$APP/';";
        fi;
        cat >> "$f.new" <<NGINX
server {
    listen 80;
    server_name $host;
    return 301 https://$host\$request_uri;
}
server {
    listen 443 ssl;
    server_name $host;
    ssl_certificate /etc/nginx/module3/$host.crt;
    ssl_certificate_key /etc/nginx/module3/$host.key;
    location / {
        $auth
        $rewrite
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_pass http://$target;
    }
}
NGINX

    done
    local old;
    old=$(mktemp);
    local existed=0;
    if [[ -f $f ]]; then
        cp "$f" "$old";
        existed=1;
    fi;
    mv "$f.new" "$f";
    if nginx -t && systemctl enable --now nginx && systemctl reload nginx; then
        rm -f "$old";
    else
        if (( existed )); then
            mv "$old" "$f";
        else
            rm -f "$f" "$old";
        fi;
        return 1;
    fi
}
monitor () 
{ 
    install -d /var/log/atop /etc/systemd/system/atop.service.d;
    cat > /etc/systemd/system/atop.service.d/module3.conf <<'UNIT'
[Service]
Type=simple
ExecStart=
ExecStart=/bin/sh -ec 'exec atop -w "/var/log/atop/atop_$(date +%%Y%%m%%d)" 420'
UNIT

    local cron=/etc/cron.d/atop pid main cmd attempt;
    systemctl daemon-reload;
    systemctl enable --now atop-rotate.timer;
    if [[ -f $cron ]]; then
        sed -i -E '/^[[:space:]]*0[[:space:]]+0[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*[[:space:]]+root[[:space:]]+\/usr\/share\/atop\/atop\.daily[[:space:]]*&?[[:space:]]*$/s/^/# module3: atop-rotate.timer /' "$cron";
    fi;
    main=$(systemctl show -p MainPID --value atop);
    if [[ -s /run/atop.pid ]]; then
        pid=$(cat /run/atop.pid);
        if [[ $pid =~ ^[1-9][0-9]*$ && $pid != "$main" && -r /proc/$pid/cmdline ]]; then
            cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline");
            if [[ $cmd =~ ^/usr/bin/atop\ -w\ /var/log/atop/atop_[0-9]{8}\ [0-9]+\ $ ]]; then
                kill -USR2 "$pid";
                for attempt in {1..10};
                do
                    [[ -d /proc/$pid ]] || break;
                    sleep 1;
                done;
                [[ ! -d /proc/$pid ]] || { 
                    echo 'Проверьте второй процесс atop из cron.';
                    return 1
                };
                [[ $(cat /run/atop.pid) != "$pid" ]] || rm -f /run/atop.pid;
            fi;
        fi;
    fi;
    systemctl enable atop;
    if [[ $main == 0 || ! -r /proc/$main/cmdline || $(tr '\0' ' ' < "/proc/$main/cmdline") != "atop -w /var/log/atop/atop_$(date +%Y%m%d) 420 " ]]; then
        systemctl restart atop;
    fi;
    systemctl is-active --quiet atop
}
printing () 
{ 
    systemctl enable --now cups;
    if [[ $1 == SRV ]]; then
        local model;
        model=$(lpinfo -m | awk 'tolower($0) ~ /cups[- ]pdf/ && !found {print $1; found=1}');
        [[ -n $model ]];
        cupsctl --share-printers --remote-any;
        lpadmin -p Cups-PDF -E -v cups-pdf:/ -m "$model" -o printer-is-shared=true;
    else
        lpadmin -p Cups-PDF -E -v "ipp://$HQ_IP:631/printers/Cups-PDF" -m everywhere;
        runuser -l "$CLIENT_USER" -c 'lpoptions -d Cups-PDF';
    fi
}
inventory () 
{ 
    ans_plan;
    install -d /etc/ansible/PC-INFO;
    if ! cmp -s "$rendered" "$dest"; then
        install -b -m 644 "$rendered" "$dest";
    fi;
    ans_run
}
jail () 
{ 
    sshd -T | grep -Fx "port $SSH_PORT";
    install -d /etc/fail2ban/jail.d;
    printf '[sshd]\nenabled = true\nbackend = systemd\nport = %s\nmaxretry = 3\nbantime = 60\n' "$SSH_PORT" > /etc/fail2ban/jail.d/99-module3.local;
    fail2ban-client -t;
    systemctl enable --now fail2ban;
    systemctl restart fail2ban
}
apt_install_missing () 
{ 
    local p cached rc=0;
    local -a missing=() opts=(-o Acquire::http::Timeout=15 -o Acquire::https::Timeout=15 -o Acquire::Retries=1);
    export DEBIAN_FRONTEND=noninteractive;
    for p in "$@";
    do
        rpm -q "$p" > /dev/null 2>&1 && continue;
        if cached=$(apt_cached "$p"); then
            echo "Уже скачан, требуется установка: $p";
        fi;
        missing+=("$p");
    done;
    (( ${#missing[@]} )) || return 0;
    printf 'К установке: %s\n' "${missing[*]}";
    local output retry='';
    if ! output=$(apt-get "${opts[@]}" --no-remove -y install "${missing[@]}" 2>&1); then
        if [[ $output != *mirror.yandex.ru* || $output != *'Wrong method (without TLS)'* ]]; then
            retry=$(timeout --kill-after=5s 45s apt-get "${opts[@]}" update 2>&1) || rc=$?;
            if (( rc == 0 )); then
                retry=$(apt-get "${opts[@]}" --no-remove -y install "${missing[@]}" 2>&1) || rc=$?;
            fi;
        else
            rc=1;
        fi;
        if (( rc )); then
            if [[ $output$retry == *"Could not get lock"* || $output$retry == *"No space left"* ]]; then
                printf '%s\n' "$output" "$retry" | tail -n 10 1>&2;
                return 1;
            fi;
            apt_alt_retry install "${missing[@]}" || return 1;
        fi;
    fi;
    for p in "${missing[@]}";
    do
        rpm -q "$p" > /dev/null 2>&1 || { 
            echo "После установки отсутствует пакет $p." 1>&2;
            return 1
        };
    done;
    printf 'Установлены и проверены: %s\n' "${missing[*]}"
}
configure_https () 
{ 
    local host request cert;
    for host in "$WEB" "$APP";
    do
        request=$(guest ISP csr "$host") || return 1;
        cert=$(guest SRV sign "$host" "$request") || return 1;
        guest ISP certificate "$host" "$cert" || return 1;
    done;
    guest ISP proxy
}
configure_trust () 
{ 
    local root_cert;
    root_cert=$(guest SRV ca) || return 1;
    guest CLI certificate ca "$root_cert"
}
configure_step () 
{ 
    local step=$1 requirements=$2 title=$3 role=$4 required name=N_$4 previous=$errors;
    shift 4;
    labels[$step]="$title · ${!name}";
    for required in $requirements;
    do
        if [[ -z ${completed[$required]:-} ]]; then
            printf '  %s · %s ... ПРОПУЩЕНО. Сначала нужен шаг «%s».\n' "${!name^^}" "$title" "${labels[$required]}";
            skipped=$((skipped+1));
            return 0;
        fi;
    done;
    check "$title" "$role" "$@";
    if (( errors == previous )); then
        completed[$step]=1;
    fi
}
install_vm_packages () 
{ 
    guest "$1" install_pkgs
}
report_vm_install () 
{ 
    local role=$1 rc=$2 output=$3 name=N_$1;
    labels[packages-$role]="Установка недостающих пакетов · ${!name}";
    if (( rc == 0 )); then
        printf '  %s · установка недостающих пакетов ... ГОТОВО\n' "${!name^^}";
        completed[packages-$role]=1;
        grep -E '^(Уже скачан|Установлены с основного|Установлены и проверены)' <<< "$output" | sed 's/^/    /' || :;
    else
        errors=$((errors+1));
        printf '  %s · установка недостающих пакетов ... ОШИБКА\n' "${!name^^}";
        printf '%s\n' "$output" | tail -n 8 | sed 's/^/    /';
        echo '    Проверьте доступность пакетов в репозиториях APT.';
    fi
}
configure () 
{ 
    local role skipped=0;
    local -A completed=() labels=();
    preflight || { 
        echo 'Настройка не началась. Исправьте указанные ошибки, затем повторите запуск.';
        return 1
    };
    printf '\n── Установка пакетов ──\n';
    run_package_jobs install_vm_packages report_vm_install ISP SRV CLI BR || return 1;
    printf '\n── 1. Домен и пользователи ──\n';
    configure_step domain 'packages-BR' 'Samba AD' BR guest BR identity;
    configure_step media 'packages-BR' 'Содержимое Additional.iso' BR guest BR ready_media;
    configure_step import 'domain media' 'Импорт пользователей' BR guest BR import_ad apply;
    configure_step homes 'import packages-CLI' 'Домашние каталоги пользователей CSV' CLI import_homes apply;
    configure_step login 'homes' 'Вход из CSV · Kerberos и доступ LightDM' CLI test_import_login;
    printf '\n── 2–4. Веб-сайты и сертификаты ──\n';
    configure_step ca 'packages-SRV' 'Центр сертификации' SRV guest SRV ca;
    configure_step upstream-web 'packages-ISP' "Приложение $WEB на $UP_WEB" ISP guest ISP upstream "$WEB" "$UP_WEB";
    configure_step upstream-app 'packages-ISP' "Приложение $APP на $UP_APP" ISP guest ISP upstream "$APP" "$UP_APP";
    configure_step https 'ca upstream-web upstream-app' 'HTTPS и веб-аутентификация' ISP configure_https;
    configure_step trust 'packages-CLI ca' 'Доверие к сертификату' CLI configure_trust;
    configure_step web-page 'https trust' "Содержимое https://$WEB" CLI verify_site "$WEB" "$UP_WEB" "$MARK_WEB";
    configure_step styles 'https trust' "HTML и стили $APP по HTTPS" CLI verify_site "$APP" "$UP_APP" "$MARK_APP";
    printf '\n── 5. Мониторинг ──\n';
    configure_step monitor 'packages-SRV' 'Сбор статистики atop' SRV guest SRV monitor;
    printf '\n── 6. Печать в PDF ──\n';
    configure_step printer 'packages-SRV' 'PDF-принтер' SRV guest SRV printing;
    configure_step printer-cli 'packages-CLI printer' 'Подключение принтера' CLI guest CLI printing;
    printf '\n── 7. Ansible ──\n';
    configure_step ansible 'packages-BR media' 'Управление HQ-SRV и HQ-CLI через Ansible' BR guest BR ans_check;
    configure_step inventory 'ansible' 'Инвентаризация Ansible' BR guest BR inventory;
    printf '\n── 8. Защита SSH ──\n';
    configure_step jail 'packages-SRV' 'Защита SSH' SRV guest SRV jail;
    if (( errors || skipped )); then
        printf '\nНастройка выполнена частично. Ошибок: %d. Шагов пропущено: %d.\n' "$errors" "$skipped";
        return 1;
    fi
}
site () 
{ 
    local host=$2 url="https://$2/" marker=$4 body code;
    local -a opts=(--max-time 15 -sS);
    if [[ $host == "$WEB" ]]; then
        opts+=(-u "$WEB_USER:$WEB_PASS");
    fi;
    body=$(mktemp);
    trap "rm -f -- $(printf %q "$body")" EXIT;
    code=$(curl "${opts[@]}" -o "$body" -w '%{http_code}' "$url");
    if [[ $code != 2?? || ! -s $body ]]; then
        echo "Что сделать: $url вернул HTTP $code или пустую страницу. Проверьте Nginx на ISP и доступность приложения.";
        return 1;
    fi;
    if [[ $host == "$APP" ]]; then
        local css="https://$APP/static/css/bulma.css" result;
        if grep -Fqi "http://$APP/" "$body" || ! grep -Fq "href=\"$css\"" "$body"; then
            echo "Что сделать: проверьте HTTPS-ссылку на bulma.css в HTML $APP и sub_filter на ISP.";
            return 1;
        fi;
        result=$(curl -fsS --max-time 15 -o /dev/null -w '%{http_code} %{content_type} %{size_download}' "$css");
        [[ $result =~ ^200\ text/css([;].*)?\ [1-9][0-9]*$ ]] || { 
            echo "Что сделать: проверьте $css. Ожидается непустой CSS, получено $result.";
            return 1
        };
    fi;
    if [[ -n $marker ]]; then
        grep -Fq -- "$marker" "$body";
    else
        if [[ $(sha256sum "$body" | cut -d' ' -f1) != "$3" ]]; then
            echo 'Страница через HTTPS отличается от ответа приложения напрямую. Проверьте адрес за прокси и не меняется ли содержимое страницы между запросами.';
            return 1;
        fi;
    fi
}
web_auth () 
{ 
    local headers code;
    headers=$(curl -sS --max-time 15 -D - -o /dev/null "https://$WEB/");
    grep -Eq '^HTTP/[^ ]+ 401' <<< "$headers";
    grep -Eiq '^www-authenticate:[[:space:]]*Basic' <<< "$headers";
    code=$(curl -sS --max-time 15 -u "$WEB_USER:$WEB_PASS" -o /dev/null -w '%{http_code}' "https://$WEB/");
    case $code in 
        2??)
            return 0
        ;;
        401)
            echo "Что сделать: $WEB отклонил логин или пароль (HTTP 401). Проверьте WEB_USER и WEB_PASS."
        ;;
        500)
            echo "Что сделать: $WEB вернул HTTP 500. На ISP проверьте /var/log/nginx/error.log и доступ группы Nginx к /etc/nginx/module3.htpasswd."
        ;;
        *)
            echo "Что сделать: вход на $WEB вернул HTTP $code. Проверьте Nginx на ISP и ответ приложения."
        ;;
    esac;
    return 1
}
tls_check () 
{ 
    local host=$2 pem start end;
    pem=$(openssl s_client -connect "$host:443" -servername "$host" -verify_hostname "$host" -verify_return_error < /dev/null 2> /dev/null);
    start=$(openssl x509 -noout -startdate <<< "$pem");
    end=$(openssl x509 -noout -enddate <<< "$pem");
    (( $(date -d "${end#*=}" +%s) - $(date -d "${start#*=}" +%s) == 30*86400 ))
}
origin_hash () 
{ 
    local pattern=${APP//./\\.};
    if [[ $2 == "$APP" ]]; then
        curl -fsS --max-time 15 -H "Host: $2" "http://$3/" | sed "s|http://$pattern/|https://$APP/|g" | sha256sum | cut -d' ' -f1;
    else
        curl -fsS --max-time 15 -H "Host: $2" "http://$3/" | sha256sum | cut -d' ' -f1;
    fi
}
verify_site () 
{ 
    local digest=unused;
    if [[ -z $3 ]]; then
        digest=$(guest ISP origin_hash "$1" "$2") || return 1;
    fi;
    guest CLI site "$1" "$digest" "$3"
}
samples () 
{ 
    systemctl is-active atop;
    local pid file;
    pid=$(systemctl show -p MainPID --value atop);
    file=/var/log/atop/atop_$(date +%Y%m%d);
    systemctl is-active --quiet atop-rotate.timer || { 
        echo 'Что сделать: включите ежедневную ротацию atop-rotate.timer.';
        return 1
    };
    [[ $(tr '\0' ' ' < "/proc/$pid/cmdline") == "atop -w $file 420 " ]] || { 
        echo 'Что сделать: проверьте дату файла и интервал в systemctl status atop.';
        return 1
    };
    [[ -s $file ]];
    local summary count last matched now elapsed;
    summary=$(atop -r "$file" -P CPU | awk '$1=="CPU" {n++; ok=(prev && $3-prev==420); prev=$3} END{printf "%d %.0f %d",n,prev,ok}');
    read -r count last matched <<< "$summary";
    now=$(date +%s);
    if (( matched && now >= last && now-last <= 450 )); then
        return 0;
    fi;
    elapsed=$(ps -o etimes= -p "$pid");
    if (( count >= 1 && now >= last && now < last + 420 && (count == 1 || elapsed < 420) )); then
        echo "До второй записи atop осталось примерно $((last+420-now)) с.";
        return 75;
    fi;
    echo 'Нет двух последовательных записей через 420 с или журнал atop перестал обновляться.';
    return 1
}
printer_tools () 
{ 
    rpm -q cups alterator-printers system-config-printer || { 
        echo 'Что сделать: на HQ-CLI установите cups alterator-printers system-config-printer.';
        return 1
    };
    lpstat -p Cups-PDF
}
send_job () 
{ 
    local token=$2;
    lpstat -v Cups-PDF | grep -F "ipp://$HQ_IP:631/printers/Cups-PDF";
    runuser -l "$CLIENT_USER" -c 'LC_ALL=C lpstat -d' | grep -F 'default destination: Cups-PDF';
    printf '%s\n' "$token" | runuser -l "$CLIENT_USER" -c "lp -t $token"
}
pdf_created () 
{ 
    local i f;
    lpstat -p Cups-PDF;
    for ((i=0; i<30; i++))
    do
        f=$(find "$PDF_DIR" -type f -iname "*$2*.pdf" -print -quit);
        if [[ -n $f && $(head -c5 "$f") == '%PDF-' ]]; then
            echo "$f";
            return;
        fi;
        sleep 1;
    done;
    echo "Проверьте Out в cups-pdf.conf и каталог $PDF_DIR";
    return 1
}
yaml_results () 
{ 
    local n;
    for n in "$N_SRV" "$N_CLI";
    do
        local ip=$HQ_IP;
        [[ $n == "$N_SRV" ]] || ip=$CLI_IP;
        python3 - "$n" "$ip" <<'PY'
import sys,yaml
from pathlib import Path
name,ip=sys.argv[1:]
files=[p for p in Path("/etc/ansible/PC-INFO").glob("*.yml") if p.stem.lower()==name.lower()]
if len(files)!=1:
    sys.exit(f"Что сделать: проверьте /etc/ansible/PC-INFO. Для {name} нужен один файл .yml, найдено {len(files)}.")
r=yaml.safe_load(files[0].read_text())
if not isinstance(r,dict) or str(r.get("Hostname")).lower()!=name.lower() or str(r.get("IP_Address"))!=ip:
    sys.exit(f"Что сделать: проверьте {files[0]}. Ожидается {name}, IP основного интерфейса {ip}.")
print("[OK]",r["Hostname"],r["IP_Address"])
PY

    done
}
check_play () 
{ 
    ans_plan;
    cmp -s "$rendered" "$dest" || { 
        echo "Что сделать: обновите $dest при повторной настройке." 1>&2;
        return 1
    };
    ans_run
}
jail_status () 
{ 
    fail2ban-client status sshd;
    [[ $(fail2ban-client get sshd maxretry) == 3 && $(fail2ban-client get sshd bantime) == 60 ]];
    local action found=0;
    for action in $(fail2ban-client get sshd actions | tail -n +2);
    do
        if [[ $(fail2ban-client get sshd action "$action" port) == "$SSH_PORT" ]]; then
            found=1;
        fi;
    done;
    (( found ));
    sshd -T | grep -Fx "port $SSH_PORT"
}
ban_test () 
{ 
    local addr=192.0.2.173 i;
    [[ $(fail2ban-client get sshd banned "$addr") == 0 ]];
    fail2ban-client set sshd banip "$addr";
    [[ $(fail2ban-client get sshd banned "$addr") == 1 ]];
    for ((i=0; i<15; i++))
    do
        sleep 5;
        if [[ $(fail2ban-client get sshd banned "$addr") == 0 ]]; then
            return 0;
        fi;
    done;
    echo "Проверьте авторазбан $addr";
    return 1
}
manual () 
{ 
    printf '[ВРУЧНУЮ] %s\n' "$1";
    pending=$((pending+1))
}
verify () 
{ 
    local token="module3-$(date +%s)-$$" pending=0 before atop_wait=0;
    printf '\n── 1. Пользователи домена ──\n';
    check 'Учётные записи, подразделения, атрибуты и сроки паролей CSV' BR guest BR import_ad verify;
    check 'DNS и членство в домене' CLI guest CLI identity;
    check 'Домашние каталоги пользователей CSV' CLI import_homes verify;
    check 'Первая запись CSV · Kerberos и доступ LightDM' CLI test_import_login;
    manual 'HQ-CLI · войдите в графический сеанс с логином имя.фамилия и паролем из Users.csv.';
    printf '\n── 2. Обратный прокси Nginx ──\n';
    check "Приложение HQ через $UP_WEB" ISP guest ISP upstream "$WEB" "$UP_WEB";
    check "Testapp через $UP_APP" ISP guest ISP upstream "$APP" "$UP_APP";
    check "Содержимое https://$WEB" CLI verify_site "$WEB" "$UP_WEB" "$MARK_WEB";
    check "HTML и CSS https://$APP" CLI verify_site "$APP" "$UP_APP" "$MARK_APP";
    printf '\n── 3. Авторизация на сайте HQ ──\n';
    check 'Запрос пароля и вход на сайт' CLI guest CLI web_auth;
    printf '\n── 4. Доверие и срок сертификатов ──\n';
    check "Сертификат $WEB · 30 дней" CLI guest CLI tls_check "$WEB";
    check "Сертификат $APP · 30 дней" CLI guest CLI tls_check "$APP";
    manual "HQ-CLI · откройте https://$WEB/ и https://$APP/ в браузере и проверьте доверие.";
    printf '\n── 5. Мониторинг atop ──\n';
    check 'Журнал atop: две записи через 420 с' SRV guest SRV samples;
    printf '\n── 6. Печать в PDF ──\n';
    check 'Очередь Cups-PDF и графические настройки печати' CLI guest CLI printer_tools;
    before=$errors;
    check 'Принтер по умолчанию и отправка задания' CLI guest CLI send_job "$token";
    if (( errors == before )); then
        check 'PDF тестового задания' SRV guest SRV pdf_created "$token";
    else
        echo '  HQ-SRV · проверка PDF ... ПРОПУЩЕНО. Не удалось отправить задание.';
    fi;
    printf '\n── 7. Инвентаризация Ansible ──\n';
    check 'Плейбук с ISO и два YAML с именами и IPv4' BR guest BR check_play;
    printf '\n── 8. Защита SSH с Fail2ban ──\n';
    before=$errors;
    check 'Активный jail, порт, порог и срок' SRV guest SRV jail_status;
    if (( errors == before )); then
        check 'Тестовая блокировка и автоматическое снятие (до 75 с)' SRV guest SRV ban_test;
    else
        echo '  HQ-SRV · тест блокировки ... ПРОПУЩЕНО. Сначала исправьте jail sshd.';
    fi;
    if (( atop_wait )); then
        printf '\n── 5. Повторная проверка atop ──\n';
        atop_wait=0;
        check 'Журнал atop: две записи через 420 с' SRV guest SRV samples;
    fi;
    printf '\n── Результат проверки ──\nОшибок: %d. Проверить вручную: %d.\n' "$errors" "$pending";
    (( errors == 0 )) || return 1;
    if (( atop_wait )); then
        echo 'Проверка ещё не завершена. Повторите проверку после второй записи atop.';
        return 75;
    fi;
    echo 'Автоматические проверки пройдены.'
}
entry () 
{ 
    local errors=0 label;
    case $stage in 
        dependencies)
            label='ПАКЕТЫ · Задание 3'
        ;;
        preflight)
            label='1 из 3 · Проверка готовности'
        ;;
        configure)
            label='2 из 3 · Настройка (сначала проверяется готовность)'
        ;;
        verify)
            label='3 из 3 · Проверка результата по заданию'
        ;;
    esac;
    printf '\n── %s ──\n\n' "$label";
    case $stage in 
        dependencies)
            dependencies
        ;;
        preflight)
            preflight
        ;;
        configure)
            configure
        ;;
        verify)
            verify
        ;;
    esac
}
package_print_line () 
{ 
    local line=$1 shade;
    case $line in 
        '')
            printf '\n';
            return
        ;;
        '── '* | '  Установлены'* | '  Требуют установки'* | '  Общая команда '* | '    • '* | '    apt-get update && '*)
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
    local name=N_$1;
    printf '%s' "${!name^^}"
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
console_options () 
{ 
    COLOR_MODE=auto;
    local option;
    for option in "$@";
    do
        case $option in 
            --color | --no-color)
                COLOR_MODE=$option
            ;;
            *)
                echo "Запуск: bash ${0##*/} [--color | --no-color]" 1>&2;
                return 2
            ;;
        esac;
    done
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
    if ! grep -Eq '^ID="?altlinux"?$' /etc/os-release || ! grep -Eq '^VERSION_ID="?11([."]|$)' /etc/os-release || [[ $(uname -m) != x86_64 ]]; then
        echo 'Причина: временный репозиторий p11 разрешён только на ALT 11 x86_64.' 1>&2;
        return 1;
    fi;
    printf 'rpm [p11] https://ftp.altlinux.org/pub/distributions/ALTLinux p11/branch/%s classic\n' x86_64 noarch x86_64-i586 > "$dir/sources.list" || return 1;
    install -d "$dir/lists/partial" "$dir/rpms/partial" "$dir/local/partial" "$dir/yandex/partial" || return 1;
    local -a opts=(-o "Dir::Etc::sourcelist=$dir/sources.list" -o Dir::Etc::sourceparts=- -o "Dir::State::lists=$dir/lists/" -o "Dir::Cache::archives=$dir/rpms/" -o "Dir::Cache::pkgcache=$dir/pkgcache.bin" -o "Dir::Cache::srcpkgcache=$dir/srcpkgcache.bin" -o Acquire::https::Timeout=30 -o Acquire::Retries=1);
    if [[ -s $dir/yandex.list && -z $(find "$lists" -name 'mirror.yandex.ru_altlinux_p11_branch_*_base_pkglist.classic' -cmin -1440 -print -quit) ]]; then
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
apt_cached () 
{ 
    local spec=$1 p=${1%%=*} file info;
    [[ $p != /* ]] || return 1;
    for file in /var/cache/apt/archives/"$p"[_-]*.rpm;
    do
        [[ -s $file ]] || continue;
        info=$(rpm -qp --qf '%{NAME}=%{VERSION}-%{RELEASE}' "$file" 2> /dev/null) || continue;
        if [[ ${info%%=*} == "$p" && ( $spec == "$p" || $spec == "$info" ) ]]; then
            printf '%s\n' "$file";
            return 0;
        fi;
    done;
    return 1
}
stage_console () 
{ 
    local line shade;
    console_options "$@";
    if [[ $COLOR_MODE == auto && -t 1 && -z ${NO_COLOR+x} && ${TERM:-} != dumb ]]; then
        COLOR_MODE=--color;
    fi;
    if [[ $COLOR_MODE != --color ]]; then
        export NO_COLOR=1;
        entry < /dev/null;
        return;
    fi;
    local -a child=(--no-color);
    local package_section=0;
    if [[ $stage == dependencies ]]; then
        package_section=1;
    fi;
    local status_pattern='^  ([^ ]+) · ([0-9]+\. )?(.+) \.\.\. (ОК|ГОТОВО|ОШИБКА|ПРОПУЩЕНО|ОЖИДАНИЕ|ВРУЧНУЮ)(.*)$';
    bash "$0" "${child[@]}" 2>&1 | while IFS= read -r line || [[ -n $line ]]; do
        if [[ $stage == configure && $line == '── '* && $line != *' · VMID '* ]]; then
            package_section=0;
            if [[ $line == '── Установка пакетов ──' ]]; then
                package_section=1;
            fi;
        fi;
        if (( package_section )); then
            package_print_line "$line";
            continue;
        fi;
        if [[ ( $stage == configure || $stage == verify ) && $line =~ $status_pattern ]]; then
            case ${BASH_REMATCH[4]} in 
                ОК | ГОТОВО)
                    shade=92
                ;;
                ОШИБКА)
                    shade=91
                ;;
                ПРОПУЩЕНО | ОЖИДАНИЕ | ВРУЧНУЮ)
                    shade='38;5;215'
                ;;
            esac;
            printf '  \033[1;36m%-12s\033[0m  \033[38;5;111m%s\033[0m  \033[1;%sm%s\033[0m\033[38;5;186m%s\033[0m\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}" "$shade" "${BASH_REMATCH[4]/ОК/ГОТОВО}" "${BASH_REMATCH[5]}";
            continue;
        fi;
        case $line in 
            '')
                printf '\n';
                continue
            ;;
            '── '*)
                shade='1;33'
            ;;
            *' ... ГОТОВО' | *' ... ОК' | '[OK]'* | 'Стенд готов к настройке.' | 'Автоматические проверки пройдены.')
                shade=92
            ;;
            *' ... ОШИБКА' | 'Настройка заблокирована.'* | 'Настройка не началась.'* | 'Задание не принято.'* | 'Гостевая команда:'* | 'E: '*)
                shade=91
            ;;
            *' ... ПРОПУЩЕНО.'* | 'Настройка выполнена частично.'*)
                shade='38;5;186'
            ;;
            *'пропущены.' | *'пропущенными проверками:'* | '  '[0-9]* | '     '* | '[ВРУЧНУЮ]'* | '[ОЖИДАЕТ ПРОВЕРКИ]'* | '[СО СЛОВ ОПЕРАТОРА]'* | 'Введите подтверждение'* | 'Ожидают ручного подтверждения:'*)
                shade='38;5;186'
            ;;
            *)
                shade='38;5;110'
            ;;
        esac;
        printf '\033[%sm%s\033[0m\n' "$shade" "$line";
    done
}
stage_console "$@"
