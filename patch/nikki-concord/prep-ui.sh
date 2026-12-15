#!/bin/sh
set -eu
root=${1:-}
[ -d "$root" ] || { echo "补丁根目录不存在：$root" >&2; exit 1; }
PYTHON_BIN=${PYTHON_BIN:-python3}
command -v "$PYTHON_BIN" >/dev/null 2>&1 || PYTHON_BIN=python
"$PYTHON_BIN" - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
errors = []


def fail(msg):
    errors.append(msg)


def read_text(path):
    try:
        with open(path, "r", encoding="utf-8", newline="") as f:
            return f.read()
    except FileNotFoundError:
        fail(f"缺少文件：{path}")
        return None


def write_text(path, text):
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def replace_method(src, name, block):
    pat = re.compile(r"(?ms)^([ \t]*)" + re.escape(name) + r"[ \t]*:[ \t]*\{\n.*?^\1\},")
    matches = list(pat.finditer(src))
    if len(matches) != 1:
        raise RuntimeError(f"找不到唯一的 {name} 方法块（匹配到 {len(matches)} 处）")
    m = matches[0]
    return src[:m.start()] + block + src[m.end():]


# 1. 后端：版本直读包数据库；无升级任务时 upgrade_status 快速返回
backend = root / "usr/share/rpcd/ucode/luci.nikkic"
src = read_text(backend)
if src is not None and "NIKKIC_UI_PATCH_FAST_VERSION_V1" not in src:
    try:
        anchor = "const methods = {"
        if src.count(anchor) != 1:
            raise RuntimeError("luci.nikkic 的 const methods 锚点不唯一")
        helpers = """// NIKKIC_UI_PATCH_FAST_VERSION_V1
function installed_app_version() {
    const dbs = [
        ['/lib/apk/db/installed', /(^|\\n)P:luci-app-nikki-concord\\nV:([^\\n\\r]+)/, 8 * 1024 * 1024],
        ['/usr/lib/opkg/status', /(^|\\n)Package: luci-app-nikki-concord\\nVersion: ([^\\n\\r]+)/, 4 * 1024 * 1024]
    ];
    for (let spec in dbs) {
        const raw = readfile(spec[0], spec[2]);
        if (!raw) continue;
        const m = match(raw, spec[1]);
        if (m && m[2]) return trim(m[2]);
    }
    return '';
}

function core_version() {
    const file = readfile('/usr/libexec/nikkic/core-version', 256);
    if (file) {
        const ver = trim(file);
        if (ver) return match(ver, /^concord/i) ? ver : ('Concord ' + ver);
    }
    const process = popen('/etc/nikkic/scripts/core.sh -v');
    if (!process) return '';
    const value = trim(process.read('all'));
    process.close();
    return value;
}

"""
        src = src.replace(anchor, helpers + anchor, 1)
        src = replace_method(src, "version", """\tversion: {
\t\tcall: function() {
\t\t\tlet app = installed_app_version();
\t\t\tif (!app) {
\t\t\t\tlet process;
\t\t\t\tif (system('command -v opkg >/dev/null 2>&1') == 0) {
\t\t\t\t\tprocess = popen('opkg list-installed luci-app-nikki-concord | cut -d " " -f 3');
\t\t\t\t\tif (process) {
\t\t\t\t\t\tapp = trim(process.read('all'));
\t\t\t\t\t\tprocess.close();
\t\t\t\t\t}
\t\t\t\t} else if (system('command -v apk >/dev/null 2>&1') == 0) {
\t\t\t\t\tprocess = popen('apk list -I luci-app-nikki-concord | cut -d " " -f 1 | cut -d "-" -f 5-');
\t\t\t\t\tif (process) {
\t\t\t\t\t\tapp = trim(process.read('all'));
\t\t\t\t\t\tprocess.close();
\t\t\t\t\t}
\t\t\t\t}
\t\t\t}
\t\t\treturn { app: app, core: core_version() };
\t\t}
\t},""")
        src = replace_method(src, "status", """    status: {
        call: function() {
            const bus = connect();
            const service = bus?.call('service', 'list', { name: 'nikkic' });
            if (type(service) != 'object')
                return { running: null };
            const instances = service?.nikkic?.instances;
            if (!instances?.nikkic?.running)
                return { running: false };
            return { running: true, state: 'ready' };
        }
    },""")
        src = replace_method(src, "upgrade_status", """    upgrade_status: {
        call: function() {
            const entries = lsdir('/tmp') || [];
            let busy = false;
            let state = null;
            for (let name in entries) {
                if (match(name, /^nikkic-upgrade\\.[A-Za-z0-9]{6}$/)) {
                    busy = true;
                    break;
                }
                if (name == 'nikkic-upgrade-state.json') {
                    const raw = readfile('/tmp/nikkic-upgrade-state.json', 64 * 1024);
                    if (raw) {
                        try {
                            state = json(raw);
                        } catch (error) {
                            state = null;
                        }
                    }
                }
            }
            if (!busy) {
                if (!state)
                    return { state: 'idle', current: installed_app_version() };
                if (state.state != 'running')
                    return state;
            }
            const process = popen('/etc/nikkic/scripts/upgrade.sh status');
            if (!process)
                return state && state.state != 'running' ? state : { state: 'idle', current: installed_app_version() };
            const response = process.read('all');
            process.close();
            try {
                return response ? json(response) : { state: 'idle', current: installed_app_version() };
            } catch (error) {
                return { state: 'idle', current: installed_app_version() };
            }
        }
    },""")
        write_text(backend, src)
        print("  LuCI 加载提速补丁：后端版本/升级状态快速路径已应用")
    except Exception as exc:
        fail(f"luci.nikkic 补丁失败：{exc}")

# 2. health.sh：核心状态只查运行与 /health，去掉开销大的 /providers/rules 轮询
health = root / "etc/nikkic/scripts/health.sh"
src = read_text(health)
if src is not None and "NIKKIC_UI_PATCH_LIGHT_HEALTH_V1" not in src:
    try:
        old_tail = r"""providers=$(curl --noproxy '*' --silent --fail --max-time 2 --unix-socket "$socket" \
    http://localhost/providers/rules) || unavailable
printf '%s' "$providers" | jsonfilter -e '@.providers' >/dev/null || unavailable
pending=$(printf '%s' "$providers" | jsonfilter -e '@.providers.*.updatedAt' |
    awk '/^0001-01-01/ { n++ } END { print n+0 }')
if [ "$pending" -gt 0 ]; then
    printf '{"state":"rules-pending","pending":%s}\n' "$pending"
else
    printf '%s\n' '{"state":"ready"}'
fi
"""
        new_tail = "printf '%s\\n' '{\"state\":\"ready\"}'\n"
        if src.count(old_tail) != 1:
            raise RuntimeError("找不到唯一的 /providers/rules 检查区段")
        header = "#!/bin/sh\nset -eu\n"
        if src.count(header) != 1:
            raise RuntimeError("找不到唯一的 health.sh 文件头")
        src = src.replace(header, header + "# NIKKIC_UI_PATCH_LIGHT_HEALTH_V1\n", 1)
        src = src.replace(old_tail, new_tail, 1)
        for token in ["/providers/rules", "rules-pending"]:
            if token in src:
                raise RuntimeError("health.sh 仍残留规则集轮询：" + token)
        write_text(health, src)
        print("  LuCI 加载提速补丁：health.sh 精简为核心状态快速检查")
    except Exception as exc:
        fail(f"health.sh 补丁失败：{exc}")

# 3. 经典 UI：移除升级入口，首屏不等待 status，异步回填状态
classic = root / "www/luci-static/resources/view/nikkic/classic/app.js"
src = read_text(classic)
if src is not None and "NIKKIC_UI_PATCH_CLASSIC_V2" not in src:
    try:
        pat = re.compile(r"(?m)^function renderStatus\(running\) \{\nreturn updateStatus\((E\([^\n]*\)),running\);\n\}")
        m = pat.search(src)
        if not m:
            raise RuntimeError("找不到 renderStatus 函数")
        src = src[:m.start()] + "let statusInput=null;\n// NIKKIC_UI_PATCH_CLASSIC_V2\nfunction renderStatus(running) {\nstatusInput=" + m.group(1) + ";\nreturn updateStatus(statusInput,running);\n}" + src[m.end():]

        old_update = """function updateStatus(element,running) {
if (element) {
element.title='';
"""
        new_update = """function updateStatus(element,running) {
if (element) {
element.title='';
if (running&&running.running===null) {
element.style.color='';
element.value='…';
return element;
}
"""
        if src.count(old_update) != 1:
            raise RuntimeError("找不到唯一的 updateStatus 函数头")
        src = src.replace(old_update, new_update, 1)

        pat = re.compile(r"(nikkic\.version\(\),\s*)nikkic\.status\(\),(\s*nikkic\.listProfiles\(\),)")
        if len(pat.findall(src)) != 1:
            raise RuntimeError("找不到唯一的 load() 中 nikkic.status() 调用")
        src = pat.sub(r"\1Promise.resolve({running:null}),\2", src, count=1)

        old_tail = "nikkic.configWarnings(),\nnikkic.upgradeStatus?nikkic.upgradeStatus():Promise.resolve({state:'idle'})\n"
        if src.count(old_tail) != 1:
            raise RuntimeError("找不到唯一的 load() 中 upgradeStatus 调用")
        src = src.replace(old_tail, "nikkic.configWarnings()\n", 1)

        start = src.find("function setUpdateBox(kind,...content) {")
        end = src.find("showWarnings(data[4]);")
        if start < 0 or end < 0 or end <= start:
            raise RuntimeError("找不到升级提示函数区段")
        src = src[:start] + src[end:]

        for snippet, desc in [
            ("const updateBox=E('div',{class:'alert-message notice',hidden:''});\n", "updateBox"),
            ("let upgradeActive=false;\nlet upgradeSeenAt=null;\nlet previousUpgrade;\n", "升级状态变量"),
            ("if (data[5]?.state==='running')\nshowUpgradeState(data[5]);\n", "初始升级提示"),
        ]:
            if src.count(snippet) != 1:
                raise RuntimeError("找不到唯一的升级界面代码：" + desc)
            src = src.replace(snippet, "", 1)

        if src.count("const running=data[2];") != 1:
            raise RuntimeError("找不到唯一的 const running=data[2]")
        src = src.replace("const running=data[2];", "let running=data[2];", 1)

        old_cfg = "return renderStatus(nikkic.statusDuringUpgrade(running,upgradeSeenAt));"
        if src.count(old_cfg) != 1:
            raise RuntimeError("找不到唯一的 core_status.cfgvalue")
        src = src.replace(old_cfg, "return renderStatus(running);", 1)

        old_poll = """poll.add(function () {
const tasks=[nikkic.status(),nikkic.configWarnings()];
if (upgradeActive&&nikkic.upgradeStatus)
tasks.push(nikkic.upgradeStatus());
return Promise.all(tasks).then(function ([running,report,upgrade]) {
showWarnings(report);
if (upgrade)
showUpgradeState(upgrade);
running=nikkic.statusDuringUpgrade(running,upgradeSeenAt);
updateStatus(document.getElementById('core_status'),running);
});
});"""
        new_poll = """poll.add(function () {
return Promise.all([nikkic.status(),nikkic.configWarnings()]).then(function ([running,report]) {
showWarnings(report);
updateStatus(document.getElementById('core_status'),running);
});
});"""
        if src.count(old_poll) != 1:
            raise RuntimeError("找不到唯一的经典 UI 轮询块")
        src = src.replace(old_poll, new_poll, 1)

        old_btn = """o=s.option(form.Button,'check_update');
o.inputstyle='action';
o.inputtitle=_('Check Update');
o.onclick=function () {
if (upgradeActive)
return nikkic.upgradeStatus().then(showUpgradeState);
setUpdateBox('notice',E('strong',{},_('Checking for updates...')));
return nikkic.checkUpdate().then(showCheckResult);
};
"""
        if src.count(old_btn) != 1:
            raise RuntimeError("找不到唯一的检查更新按钮")
        src = src.replace(old_btn, "", 1)

        old_dashboard = """o=s.option(form.Button,'update_dashboard');
o.inputstyle='positive';
o.inputtitle=_('Update Dashboard');
o.onclick=function () {
return nikkic.updateDashboard();
};
"""
        if src.count(old_dashboard) != 1:
            raise RuntimeError("找不到唯一的更新面板按钮")
        src = src.replace(old_dashboard, "", 1)

        old_ret = "return Promise.resolve(m.render()).then(node=>[warningBox,updateBox,node]);"
        if src.count(old_ret) != 1:
            raise RuntimeError("找不到唯一的 render 返回值")
        new_ret = """nikkic.status().then(function (st) {
running=st;
updateStatus(statusInput,running);
}).catch(function () {});
return Promise.resolve(m.render()).then(node=>[warningBox,node]);"""
        src = src.replace(old_ret, new_ret, 1)

        for token in [
            "upgradeStatus", "checkUpdate", "upgradeApp", "check_update",
            "showUpgradeState", "startUpgrade", "showCheckResult", "updateBox",
            "upgradeActive", "upgradeSeenAt", "previousUpgrade", "setUpdateBox",
            "dismissUpdateBox", "phaseLabel", "formatSize", "statusDuringUpgrade",
            "updateDashboard", "update_dashboard", "Update Dashboard",
        ]:
            if token in src:
                raise RuntimeError("经典 UI 仍残留升级相关代码：" + token)

        write_text(classic, src)
        print("  LuCI 裁剪补丁：经典 UI 移除升级入口并保持首屏非阻塞渲染")
    except Exception as exc:
        fail(f"classic/app.js 补丁失败：{exc}")

# 4. 经典 UI 隐藏 Modern UI 切换按钮
ui = root / "www/luci-static/resources/tools/nikkic-ui.js"
src = read_text(ui)
if src is not None and "NIKKIC_UI_PATCH_HIDE_MODERN_SWITCH_V1" not in src:
    try:
        old_switch = "if (viewName==='app') injectClassicSwitch(nodes);"
        if src.count(old_switch) != 1:
            raise RuntimeError("找不到唯一的 Modern UI 切换按钮注入点")
        src = src.replace(old_switch, "// NIKKIC_UI_PATCH_HIDE_MODERN_SWITCH_V1", 1)
        write_text(ui, src)
        print("  LuCI 裁剪补丁：隐藏经典页面的 Modern UI 切换按钮")
    except Exception as exc:
        fail(f"nikkic-ui.js 补丁失败：{exc}")

# 5. 现代 UI：同样移除升级入口和自动升级查询
modern = root / "www/luci-static/resources/view/nikkic/app.js"
src = read_text(modern)
if src is not None and "NIKKIC_UI_PATCH_MODERN_CUT_UPGRADE_V1" not in src:
    try:
        if src.count("nikkic.overview('vsu')") != 1:
            raise RuntimeError("找不到唯一的 overview('vsu') 调用")
        src = src.replace("nikkic.overview('vsu')", "nikkic.overview('vs')", 1)

        start = src.find("function phaseLabel(st) {")
        end = src.find("const appSpec={")
        if start < 0 or end < 0 or end <= start:
            raise RuntimeError("找不到 phaseLabel/phasePercent 区段")
        src = src[:start] + "// NIKKIC_UI_PATCH_MODERN_CUT_UPGRADE_V1\n" + src[end:]

        for snippet, desc in [
            ("const initUpgrade=ov.upgrade||{state:'idle'};\n", "initUpgrade"),
            ("let upgradeActive=false;\nlet upgradeSeenAt=null;\nlet previousUpgrade='';\n", "升级状态变量"),
        ]:
            if src.count(snippet) != 1:
                raise RuntimeError("找不到唯一的升级界面代码：" + desc)
            src = src.replace(snippet, "", 1)

        start = src.find("function showUpgradeState(st) {")
        end = src.find("const openDashBtn=E('button',{")
        if start < 0 or end < 0 or end <= start:
            raise RuntimeError("找不到现代 UI 升级提示函数区段")
        src = src[:start] + src[end:]

        old_btn = """E('button',{
type:'button',
class:'nk-tile-btn',
click:function () {
if (upgradeActive) return nikkic.upgradeStatus().then(showUpgradeState);
shell.setFeed('upgrade',false,[E('div',{},_('Checking for updates...'))]);
return nikkic.checkUpdate().then(showCheckResult);
}
},[ui.svgEl('download'),E('span',{},_('Check Update'))]),
"""
        if src.count(old_btn) != 1:
            raise RuntimeError("找不到唯一的现代 UI 检查更新按钮")
        src = src.replace(old_btn, "", 1)

        old_init = "if (initUpgrade.state==='running') showUpgradeState(initUpgrade);\n"
        if src.count(old_init) != 1:
            raise RuntimeError("找不到唯一的初始升级提示")
        src = src.replace(old_init, "", 1)

        old_status = "shell.applyStatus(nikkic.statusDuringUpgrade(initStatus,upgradeSeenAt));"
        if src.count(old_status) != 1:
            raise RuntimeError("找不到唯一的初始状态应用")
        src = src.replace(old_status, "shell.applyStatus(initStatus);", 1)

        old_poll = """ui.attachPolling(function () {
return nikkic.overview(upgradeActive?'u':'').then(function (r) {
if (r.upgrade) showUpgradeState(r.upgrade);
shell.applyStatus(nikkic.statusDuringUpgrade(r.status,upgradeSeenAt));
syncRunningUI(r.status);
shell.applyWarnings(r.warnings);
});
},5);"""
        new_poll = """ui.attachPolling(function () {
return nikkic.overview('').then(function (r) {
shell.applyStatus(r.status);
syncRunningUI(r.status);
shell.applyWarnings(r.warnings);
});
},5);"""
        if src.count(old_poll) != 1:
            raise RuntimeError("找不到唯一的现代 UI 轮询块")
        src = src.replace(old_poll, new_poll, 1)

        for token in [
            "upgradeStatus", "checkUpdate", "upgradeApp", "showUpgradeState",
            "showCheckResult", "upgradeActive", "upgradeSeenAt", "previousUpgrade",
            "initUpgrade", "statusDuringUpgrade", "phaseLabel", "phasePercent",
            "Check Update", "Upgrade Now", "Checking for updates",
        ]:
            if token in src:
                raise RuntimeError("现代 UI 仍残留升级相关代码：" + token)

        write_text(modern, src)
        print("  LuCI 裁剪补丁：现代 UI 移除升级入口与自动升级查询")
    except Exception as exc:
        fail(f"app.js 补丁失败：{exc}")

if errors:
    for err in errors:
        print("  ✗ " + err, file=sys.stderr)
    sys.exit(1)
PY
