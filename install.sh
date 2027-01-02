#!/bin/bash
# OMEN Control Single-Writer Installer (status | install | rollback | smoke-test)
# - Backs up Zfan.app / CPUctl.app / LaunchAgents / LaunchDaemons with manifest.tsv
# - Resets EC fan to auto during handover to prevent stuck manual speed
# - Atomically validates & installs root:wheel 0755 helper + root:wheel 0440 sudoers
# - Supports idempotent full rollback restoring root:wheel 0644 system LaunchDaemons
set -euo pipefail

export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="${SCRIPT_DIR}/build/OMEN Control.app"
HELPER_SRC="${SCRIPT_DIR}/helper/omen-control-helper"
SUDOERS_SRC="${SCRIPT_DIR}/helper/omen-control.sudoers"

APP_DST="/Applications/OMEN Control.app"
HELPER_DST="/usr/local/libexec/omen-control-helper"
SUDOERS_DST="/etc/sudoers.d/omen-control"
BACKUP_ROOT="/Users/Shared/omen-control-backups"
LATEST_LINK="${BACKUP_ROOT}/latest"

REAL_USER="${SUDO_USER:-$(/usr/bin/stat -f%Su /dev/console 2>/dev/null || /usr/bin/id -un)}"
REAL_UID="$(/usr/bin/id -u "${REAL_USER}")"
REAL_HOME="$(/usr/bin/dscl . -read "/Users/${REAL_USER}" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')"
if [[ -z "${REAL_HOME}" ]]; then
    REAL_HOME="/Users/${REAL_USER}"
fi
AGENT_LABEL="com.omen.control.agent"
AGENT_PLIST="${REAL_HOME}/Library/LaunchAgents/${AGENT_LABEL}.plist"

need_root() {
    local subcmd="$1"
    if [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
        echo "需要 root 权限，请执行：" >&2
        echo "  sudo bash \"${SCRIPT_DIR}/install.sh\" ${subcmd}" >&2
        exit 1
    fi
}

reset_ec_fan_auto_verified() {
    local cur=""
    cur="$(/usr/sbin/sysctl -n kern.ecfan 2>/dev/null || true)"
    if [[ -z "${cur}" ]]; then
        echo "[fan] kern.ecfan 不可读，跳过复位"
        return 0
    fi
    if [[ "${cur}" != *"manual=1"* ]]; then
        echo "[fan] EC 已处于自动态 (manual=0)"
        return 0
    fi
    local attempt
    for attempt in 1 2 3; do
        /usr/sbin/sysctl -w kern.ecfan_set=auto >/dev/null 2>&1 || true
        /bin/sleep 0.2
        cur="$(/usr/sbin/sysctl -n kern.ecfan 2>/dev/null || true)"
        if [[ "${cur}" != *"manual=1"* ]]; then
            echo "[fan] EC 已复位至 auto（第 ${attempt} 次校验通过）"
            return 0
        fi
    done
    echo "[fan] WARN: 3 次尝试后 EC 仍报 manual=1" >&2
    return 1
}

bootout_plist() {
    local domain="$1"
    local plist_path="$2"
    local label="$3"
    if [[ "${domain}" == "system" ]]; then
        /bin/launchctl bootout "system/${label}" >/dev/null 2>&1 || \
        /bin/launchctl bootout system "${plist_path}" >/dev/null 2>&1 || true
    else
        /bin/launchctl bootout "gui/${REAL_UID}/${label}" >/dev/null 2>&1 || \
        /bin/launchctl bootout "gui/${REAL_UID}" "${plist_path}" >/dev/null 2>&1 || true
    fi
}

bootstrap_plist() {
    local domain="$1"
    local plist_path="$2"
    if [[ "${domain}" == "system" ]]; then
        /bin/launchctl bootstrap system "${plist_path}" >/dev/null 2>&1 || true
    else
        /bin/launchctl bootstrap "gui/${REAL_UID}" "${plist_path}" >/dev/null 2>&1 || true
    fi
}

cmd_status() {
    echo "=== OMEN Control 部署状态 ==="
    echo "Console User : ${REAL_USER} (uid=${REAL_UID})"
    if [[ -d "${APP_DST}" ]]; then
        echo "App          : INSTALLED (${APP_DST})"
    else
        echo "App          : NOT INSTALLED"
    fi
    if [[ -d "${APP_DST}/Contents/PlugIns/OMENWidget.appex" ]]; then
        echo "Widget       : EMBEDDED (OMENWidget.appex)"
    else
        echo "Widget       : NONE"
    fi
    if [[ -f "${HELPER_DST}" ]]; then
        echo "Helper       : $(/usr/bin/stat -f '%Su:%Sg %Lp' "${HELPER_DST}") (${HELPER_DST})"
    else
        echo "Helper       : NOT INSTALLED"
    fi
    if [[ -f "${SUDOERS_DST}" ]]; then
        local s_perm
        s_perm="$(/usr/bin/stat -f '%Su:%Sg %Lp' "${SUDOERS_DST}" 2>/dev/null || echo 'restricted')"
        echo "Sudoers      : PRESENT (${s_perm})"
    else
        echo "Sudoers      : NOT INSTALLED"
    fi
    if [[ -f "${AGENT_PLIST}" ]]; then
        echo "LoginAgent   : INSTALLED (${AGENT_LABEL})"
    else
        echo "LoginAgent   : NOT INSTALLED"
    fi

    local legacy=""
    local p
    for p in \
        /Applications/Zfan.app \
        /Applications/CPUctl.app \
        /Library/LaunchAgents/com.local.fancontrol.plist \
        /Library/LaunchDaemons/com.local.zfanboot.plist \
        /Library/LaunchAgents/com.zfan.fand.plist \
        /Library/LaunchAgents/com.zfan.cpuctl.plist \
        /Library/LaunchDaemons/com.zfan.fand.plist \
        /Library/LaunchDaemons/com.zfan.cpuctl.plist \
        "${REAL_HOME}/Library/LaunchAgents/com.local.fancontrol.plist" \
        "${REAL_HOME}/Library/LaunchAgents/com.zfan.fand.plist" \
        "${REAL_HOME}/Library/LaunchAgents/com.zfan.cpuctl.plist"; do
        if [[ -e "${p}" ]]; then
            legacy="${legacy} ${p}"
        fi
    done
    if [[ -n "${legacy}" ]]; then
        echo "Legacy Items :${legacy}"
    else
        echo "Legacy Items : CLEAN (single-writer)"
    fi

    local procs=""
    procs="$(/usr/bin/pgrep -fl "OMENControl|FanControl|Zfan|CPUctl|fand" 2>/dev/null | /usr/bin/tr '\n' '; ' || true)"
    echo "Processes    : ${procs:-none}"
    echo "kern.ecfan   : $(/usr/sbin/sysctl -n kern.ecfan 2>/dev/null || echo unavailable)"
    echo "kern.cppc    : $(/usr/sbin/sysctl -n kern.cppc 2>/dev/null || echo unavailable)"
    if [[ -L "${LATEST_LINK}" ]]; then
        echo "Latest Backup: $(/usr/bin/readlink "${LATEST_LINK}")"
    else
        echo "Latest Backup: none"
    fi
}

backup_item() {
    local bdir="$1"
    local manifest="$2"
    local kind="$3"
    local orig="$4"
    local domain="$5"
    local label="$6"

    [[ -e "${orig}" ]] || return 0
    local owner_group mode rel dst
    owner_group="$(/usr/bin/stat -f '%Su:%Sg' "${orig}")"
    mode="$(/usr/bin/stat -f '%Lp' "${orig}")"
    rel="${kind}_$(/usr/bin/basename "${orig}")_${domain}"
    dst="${bdir}/${rel}"

    if [[ "${kind}" == "plist" ]]; then
        bootout_plist "${domain}" "${orig}" "${label}"
    fi

    /bin/mv "${orig}" "${dst}"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "${kind}" "${orig}" "${rel}" "${owner_group}" "${mode}" "${domain}" "${label}" >> "${manifest}"
    echo "[backup] ${orig} -> ${rel} (${owner_group} ${mode})"
}

write_login_agent_plist() {
    /bin/mkdir -p "${REAL_HOME}/Library/LaunchAgents"
    /bin/cat > "${AGENT_PLIST}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${AGENT_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${APP_DST}/Contents/MacOS/OMENControl</string>
        <string>--live</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardOutPath</key>
    <string>/tmp/omen-control.out.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/omen-control.err.log</string>
</dict>
</plist>
EOF
    /usr/sbin/chown "${REAL_USER}:staff" "${AGENT_PLIST}"
    /bin/chmod 0644 "${AGENT_PLIST}"
    /usr/bin/plutil -lint "${AGENT_PLIST}" >/dev/null
}

cmd_smoke_test() {
    echo "=== 受控实写冒烟验收（禁止触发重启）==="
    local pass=0
    local fail=0

    # 1. Single-writer process check
    if /usr/bin/pgrep -x OMENControl >/dev/null 2>&1 && \
       ! /usr/bin/pgrep -f "Zfan\.app|CPUctl\.app|/fand(\.sh)?$" >/dev/null 2>&1; then
        echo "  [PASS] 单写者进程干净（OMENControl 在线，无旧进程残留）"
        pass=$((pass + 1))
    else
        echo "  [FAIL] 进程检查未通过：$(/usr/bin/pgrep -fl 'OMENControl|FanControl|Zfan|CPUctl|fand' || true)"
        fail=$((fail + 1))
    fi

    # 2. Passwordless helper status check as real user
    if /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" status >/dev/null 2>&1; then
        echo "  [PASS] sudo -n omen-control-helper status 免密校验通过"
        pass=$((pass + 1))
    else
        echo "  [FAIL] sudo -n omen-control-helper status 失败"
        fail=$((fail + 1))
    fi

    # 3. Non-destructive CPPC round-trip (switch -> verify -> restore -> verify)
    local orig_cppc orig_min orig_max orig_epp test_max test_epp rb_test rb_restore
    orig_cppc="$(/usr/sbin/sysctl -n kern.cppc 2>/dev/null || true)"
    orig_min="$(echo "${orig_cppc}" | /usr/bin/sed -n 's/.*min=\([0-9]*\).*/\1/p')"
    orig_max="$(echo "${orig_cppc}" | /usr/bin/sed -n 's/.*max=\([0-9]*\).*/\1/p')"
    orig_epp="$(echo "${orig_cppc}" | /usr/bin/sed -n 's/.*epp=\([0-9]*\).*/\1/p')"
    if [[ -n "${orig_min}" && -n "${orig_max}" && -n "${orig_epp}" ]]; then
        if [[ "${orig_max}" -eq 115 ]]; then
            test_max=135; test_epp=128
        else
            test_max=115; test_epp=170
        fi
        /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" set-cppc "${orig_min}:${test_max}:${test_epp}"
        rb_test="$(/usr/sbin/sysctl -n kern.cppc)"
        /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" set-cppc "${orig_min}:${orig_max}:${orig_epp}"
        rb_restore="$(/usr/sbin/sysctl -n kern.cppc)"
        if [[ "${rb_test}" == *"max=${test_max} "* && "${rb_restore}" == *"max=${orig_max} "* ]]; then
            echo "  [PASS] CPPC 闭环实写校验通过（${orig_max} -> ${test_max} -> ${orig_max}）"
            pass=$((pass + 1))
        else
            echo "  [FAIL] CPPC 读回异常：test=[${rb_test}] restore=[${rb_restore}]"
            fail=$((fail + 1))
        fi
    else
        echo "  [FAIL] 无法解析 kern.cppc：[${orig_cppc}]"
        fail=$((fail + 1))
    fi

    # 4. Non-destructive Fan round-trip (auto -> manual 40% -> verify -> auto -> verify)
    local rb_m rb_a
    /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" set-fan-manual 40
    /bin/sleep 0.2
    rb_m="$(/usr/sbin/sysctl -n kern.ecfan 2>/dev/null || true)"
    /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" set-fan-auto
    /bin/sleep 0.25
    rb_a="$(/usr/sbin/sysctl -n kern.ecfan 2>/dev/null || true)"
    if [[ "${rb_m}" == *"manual=1"* && "${rb_a}" == *"manual=0"* ]]; then
        echo "  [PASS] 风扇闭环实写校验通过（manual 40% -> auto 读回 manual=0）"
        pass=$((pass + 1))
    else
        echo "  [FAIL] 风扇闭环读回异常：manual=[${rb_m}] auto=[${rb_a}]"
        fail=$((fail + 1))
    fi

    # 5. switch-gpu negative validation ONLY (NEVER triggers reboot!)
    if ! /usr/bin/sudo -u "${REAL_USER}" /usr/bin/sudo -n "${HELPER_DST}" switch-gpu invalid_mode >/dev/null 2>&1; then
        echo "  [PASS] switch-gpu 非法参数拦截正常（未触发重启）"
        pass=$((pass + 1))
    else
        echo "  [FAIL] switch-gpu 未拦截非法参数"
        fail=$((fail + 1))
    fi

    echo "=== Smoke Summary: ${pass} passed, ${fail} failed ==="
    [[ "${fail}" -eq 0 ]]
}

cmd_install() {
    need_root "install"

    # Pre-flight validation before touching any system file
    [[ -d "${APP_SRC}" ]] || { echo "ERROR: 未找到构建产物 ${APP_SRC}，请先运行 bash tools/omen-control/build.sh" >&2; exit 1; }
    [[ -f "${HELPER_SRC}" ]] || { echo "ERROR: 未找到 ${HELPER_SRC}" >&2; exit 1; }
    [[ -f "${SUDOERS_SRC}" ]] || { echo "ERROR: 未找到 ${SUDOERS_SRC}" >&2; exit 1; }
    /bin/bash -n "${HELPER_SRC}"
    /usr/bin/plutil -lint "${APP_SRC}/Contents/Info.plist" >/dev/null

    # Stage & validate sudoers BEFORE modifying system
    local tmp_sudoers
    tmp_sudoers="$(/usr/bin/mktemp /tmp/omen-sudoers.XXXXXX)"
    /bin/cat > "${tmp_sudoers}" <<EOF
# OMEN Control least-privilege sudoers (installed by install.sh)
${REAL_USER} ALL=(root) NOPASSWD: ${HELPER_DST}
EOF
    if ! /usr/sbin/visudo -cf "${tmp_sudoers}" >/dev/null 2>&1; then
        /bin/rm -f "${tmp_sudoers}"
        echo "ERROR: sudoers 模板 visudo 校验失败，已中止安装" >&2
        exit 1
    fi

    local ts bdir manifest
    ts="$(/bin/date +%Y%m%d-%H%M%S)"
    bdir="${BACKUP_ROOT}/backup-${ts}"
    manifest="${bdir}/manifest.tsv"
    /bin/mkdir -p "${bdir}"
    printf 'kind\torig_path\tbackup_rel\towner_group\tmode\tdomain\tlabel\n' > "${manifest}"

    # Failure trap: auto-rollback if any subsequent step fails
    on_install_error() {
        echo "ERROR: 安装步骤失败，触发自动回滚..." >&2
        /bin/rm -f "${tmp_sudoers}" 2>/dev/null || true
        /bin/ln -sfn "${bdir}" "${LATEST_LINK}"
        cmd_rollback "${bdir}" || true
        exit 1
    }
    trap on_install_error ERR

    # 1. Stop & backup all legacy services (system LaunchDaemons/LaunchAgents + user LaunchAgents)
    bootout_plist "gui" "${AGENT_PLIST}" "${AGENT_LABEL}"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchAgents/com.local.fancontrol.plist" "gui" "com.local.fancontrol"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchDaemons/com.local.zfanboot.plist" "system" "com.local.zfanboot"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchAgents/com.zfan.fand.plist" "gui" "com.zfan.fand"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchAgents/com.zfan.cpuctl.plist" "gui" "com.zfan.cpuctl"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchDaemons/com.zfan.fand.plist" "system" "com.zfan.fand"
    backup_item "${bdir}" "${manifest}" "plist" "/Library/LaunchDaemons/com.zfan.cpuctl.plist" "system" "com.zfan.cpuctl"
    backup_item "${bdir}" "${manifest}" "plist" "${REAL_HOME}/Library/LaunchAgents/com.local.fancontrol.plist" "gui" "com.local.fancontrol"
    backup_item "${bdir}" "${manifest}" "plist" "${REAL_HOME}/Library/LaunchAgents/com.zfan.fand.plist" "gui" "com.zfan.fand"
    backup_item "${bdir}" "${manifest}" "plist" "${REAL_HOME}/Library/LaunchAgents/com.zfan.cpuctl.plist" "gui" "com.zfan.cpuctl"

    # Terminate lingering legacy / previous processes
    /usr/bin/pkill -TERM -f "Zfan\.app|FanControl|CPUctl\.app|OMENControl" >/dev/null 2>&1 || true
    /bin/sleep 0.5
    /usr/bin/pkill -KILL -f "Zfan\.app|FanControl|CPUctl\.app|OMENControl" >/dev/null 2>&1 || true

    # Immediately hand EC fan back to auto during handover window
    reset_ec_fan_auto_verified

    # Backup legacy apps & existing helper/sudoers
    backup_item "${bdir}" "${manifest}" "app" "/Applications/Zfan.app" "none" "zfan"
    backup_item "${bdir}" "${manifest}" "app" "/Applications/CPUctl.app" "none" "cpuctl"
    backup_item "${bdir}" "${manifest}" "app" "${APP_DST}" "none" "omen"
    backup_item "${bdir}" "${manifest}" "file" "${HELPER_DST}" "none" "helper"
    backup_item "${bdir}" "${manifest}" "file" "${SUDOERS_DST}" "none" "sudoers"

    /bin/ln -sfn "${bdir}" "${LATEST_LINK}"

    # 2. Install privileged helper (root:wheel 0755) + verify readback
    /bin/mkdir -p "/usr/local/libexec"
    /bin/cp "${HELPER_SRC}" "${HELPER_DST}.tmp"
    /usr/sbin/chown root:wheel "${HELPER_DST}.tmp"
    /bin/chmod 0755 "${HELPER_DST}.tmp"
    /bin/bash -n "${HELPER_DST}.tmp"
    /bin/mv -f "${HELPER_DST}.tmp" "${HELPER_DST}"
    local src_md5 dst_md5 h_perm
    src_md5="$(/sbin/md5 -q "${HELPER_SRC}")"
    dst_md5="$(/sbin/md5 -q "${HELPER_DST}")"
    h_perm="$(/usr/bin/stat -f '%Su:%Sg:%Lp' "${HELPER_DST}")"
    [[ "${src_md5}" == "${dst_md5}" && "${h_perm}" == "root:wheel:755" ]]

    # 3. Install sudoers atomically (root:wheel 0440) + post-install visudo check
    /usr/sbin/chown root:wheel "${tmp_sudoers}"
    /bin/chmod 0440 "${tmp_sudoers}"
    /bin/mv -f "${tmp_sudoers}" "${SUDOERS_DST}"
    /usr/sbin/visudo -cf "${SUDOERS_DST}" >/dev/null

    # 4. Install OMEN Control.app + register URL schemes & WidgetKit extension
    /usr/bin/ditto "${APP_SRC}" "${APP_DST}"
    /usr/sbin/chown -R "${REAL_USER}:staff" "${APP_DST}"
    /usr/bin/codesign --verify --strict "${APP_DST}" >/dev/null
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${APP_DST}" >/dev/null 2>&1 || true

    # 5. Install & start user LaunchAgent
    write_login_agent_plist
    bootstrap_plist "gui" "${AGENT_PLIST}"
    /bin/sleep 1.2

    trap - ERR
    echo "[install] 安装完成，备份清单：${manifest}"
    cmd_status
    cmd_smoke_test
}

cmd_rollback() {
    need_root "rollback"
    local bdir="${1:-}"
    if [[ -z "${bdir}" ]]; then
        if [[ -L "${LATEST_LINK}" ]]; then
            bdir="$(/usr/bin/readlink "${LATEST_LINK}")"
        else
            echo "ERROR: 未找到备份目录（${LATEST_LINK} 不存在）" >&2
            exit 1
        fi
    fi
    local manifest="${bdir}/manifest.tsv"
    [[ -f "${manifest}" ]] || { echo "ERROR: 备份清单不存在：${manifest}" >&2; exit 1; }

    # 1. Reset EC fan to auto BEFORE stopping OMEN Control
    reset_ec_fan_auto_verified || true

    # 2. Stop & remove OMEN Control, agent, helper, sudoers (idempotent)
    bootout_plist "gui" "${AGENT_PLIST}" "${AGENT_LABEL}"
    /bin/rm -f "${AGENT_PLIST}"
    /usr/bin/pkill -TERM -x OMENControl >/dev/null 2>&1 || true
    /bin/sleep 0.4
    /usr/bin/pkill -KILL -x OMENControl >/dev/null 2>&1 || true
    /bin/rm -rf "${APP_DST}"
    /bin/rm -f "${HELPER_DST}" "${SUDOERS_DST}"

    # 3. Pass 1: Restore all apps, files, and plists with strict original ownership & permissions
    local kind orig rel owner_group mode domain label src
    while IFS=$'\t' read -r kind orig rel owner_group mode domain label; do
        [[ "${kind}" == "kind" || -z "${kind}" ]] && continue
        src="${bdir}/${rel}"
        [[ -e "${src}" ]] || continue

        /bin/rm -rf "${orig}"
        /bin/mkdir -p "$(/usr/bin/dirname "${orig}")"
        /bin/mv "${src}" "${orig}"

        if [[ "${kind}" == "plist" && "${orig}" == /Library/Launch* ]]; then
            # Explicitly restore system LaunchDaemon / LaunchAgent to root:wheel 0644
            /usr/sbin/chown root:wheel "${orig}"
            /bin/chmod 0644 "${orig}"
        else
            /usr/sbin/chown -R "${owner_group}" "${orig}" 2>/dev/null || /usr/sbin/chown "${owner_group}" "${orig}"
            if [[ "${kind}" != "app" ]]; then
                /bin/chmod "${mode}" "${orig}"
            fi
        fi
        echo "[restore] ${orig} (${kind})"
    done < "${manifest}"

    # 4. Pass 2: Bootstrap restored LaunchAgents & LaunchDaemons AFTER apps/files are back in place
    while IFS=$'\t' read -r kind orig rel owner_group mode domain label; do
        [[ "${kind}" == "plist" && -f "${orig}" ]] || continue
        bootstrap_plist "${domain}" "${orig}"
        echo "[reload] ${label} (${domain})"
    done < "${manifest}"

    echo "[rollback] 完整回滚完成（来源：${bdir}）"
    cmd_status
}

cmd_upgrade() {
    [[ -d "${APP_SRC}" ]] || { echo "ERROR: 未找到构建产物 ${APP_SRC}，请先运行 bash tools/omen-control/build.sh" >&2; exit 1; }
    /usr/bin/codesign --verify --strict "${APP_SRC}" >/dev/null
    if [[ ! -d "${APP_DST}" ]]; then
        echo "ERROR: ${APP_DST} 尚未安装，请先运行 sudo bash \"${SCRIPT_DIR}/install.sh\" install" >&2
        exit 1
    fi
    local need_helper_update=0
    if [[ -f "${HELPER_SRC}" ]]; then
        if [[ ! -f "${HELPER_DST}" ]] || ! /usr/bin/cmp -s "${HELPER_SRC}" "${HELPER_DST}"; then
            need_helper_update=1
        fi
    fi
    if [[ "${need_helper_update}" -eq 1 || ! -w "${APP_DST}" ]] && [[ "$(/usr/bin/id -u)" -ne 0 ]]; then
        need_root "upgrade"
    fi

    if [[ "${need_helper_update}" -eq 1 ]]; then
        /bin/bash -n "${HELPER_SRC}" || { echo "ERROR: helper 语法校验失败" >&2; exit 1; }
        local hbak="${BACKUP_ROOT}/helper-bak-$(/bin/date +%Y%m%d-%H%M%S)"
        /bin/mkdir -p "${BACKUP_ROOT}"
        if [[ -f "${HELPER_DST}" ]]; then
            /bin/cp -p "${HELPER_DST}" "${hbak}"
        fi
        /bin/cp -f "${HELPER_SRC}" "${HELPER_DST}.tmp"
        /usr/sbin/chown root:wheel "${HELPER_DST}.tmp"
        /bin/chmod 0755 "${HELPER_DST}.tmp"
        /bin/mv -f "${HELPER_DST}.tmp" "${HELPER_DST}"
        if ! /usr/bin/cmp -s "${HELPER_SRC}" "${HELPER_DST}"; then
            if [[ -f "${hbak}" ]]; then /bin/cp -p "${hbak}" "${HELPER_DST}"; fi
            echo "ERROR: helper 写入校验失败，已回滚" >&2
            exit 1
        fi
        echo "[upgrade] 已同步更新特权 Helper -> ${HELPER_DST} (0755 root:wheel)"
    fi

    bootout_plist "gui" "${AGENT_PLIST}" "${AGENT_LABEL}"
    /usr/bin/pkill -TERM -x OMENControl >/dev/null 2>&1 || true
    /bin/sleep 0.4
    /usr/bin/pkill -KILL -x OMENControl >/dev/null 2>&1 || true

    /bin/rm -rf "${APP_DST}"
    /usr/bin/ditto "${APP_SRC}" "${APP_DST}"
    if [[ "$(/usr/bin/id -u)" -eq 0 ]]; then
        /usr/sbin/chown -R "${REAL_USER}:staff" "${APP_DST}"
    fi
    /usr/bin/touch "${APP_DST}"
    /usr/bin/codesign --verify --strict "${APP_DST}" >/dev/null
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${APP_DST}" >/dev/null 2>&1 || true

    if [[ -f "${AGENT_PLIST}" ]]; then
        bootstrap_plist "gui" "${AGENT_PLIST}"
    else
        /usr/bin/open "${APP_DST}"
    fi
    /bin/sleep 1.2
    echo "[upgrade] 已就地升级 ${APP_DST}（原 Zfan 回滚备份保持不变）"
    cmd_status
}

case "${1:-status}" in
    status)
        cmd_status
        ;;
    install)
        cmd_install
        ;;
    upgrade)
        cmd_upgrade
        ;;
    rollback)
        cmd_rollback "${2:-}"
        ;;
    smoke-test)
        need_root "smoke-test"
        cmd_smoke_test
        ;;
    *)
        echo "用法: bash $0 {status|install|upgrade|rollback [backup_dir]|smoke-test}" >&2
        exit 1
        ;;
esac
