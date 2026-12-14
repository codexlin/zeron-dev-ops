--!strict

export type PortEntry = {
	port: number,
	host: string,
	pid: number,
	proc: string,
	cwd: string,
	cmd: string,
	mb: number,
	cpu: number,
	is_system: boolean,
}

export type ComposeTarget = {
	cwd: string,
	file: string,
	name: string,
}

export type ContainerEntry = {
	id: string,
	name: string,
	image: string,
	state: string,
	status: string,
	ports: string,
	first_port: number?,
	project: string,
}

export type GroupEntry = {
	name: string,
	procs: number,
	mb: number,
	cpu: number,
}

export type ProcEntry = {
	pid: number,
	name: string,
	mb: number,
	cpu: number,
	cmd: string,
	cwd: string,
	reason: string?,
	age_min: number?,
	protected: boolean,
}

export type HistoryPoint = {
	ts: string,
	cpu_pct: number,
	ram_pct: number,
	ai_pct: number,
	net_rx: number,
	net_tx: number,
}

export type Snapshot = {
	health: string,
	health_level: number,
	cpu_pct: number,
	cpu_cores: number,
	per_core: { number },
	cpu_temp_c: number?,
	gpu_temp_c: number?,
	nvme_temp_c: number?,
	bat_pct: number?,
	bat_status: string?,
	bat_watts: number?,
	net_rx_kbps: number,
	net_tx_kbps: number,
	disk_rw_mbs: number,
	ram_used_mb: number,
	ram_total_mb: number,
	ram_avail_mb: number,
	ram_pct: number,
	swap_used_mb: number,
	swap_total_mb: number,
	swap_pct: number,
	load1: string,
	ai_total_mb: number,
	ai_groups: { GroupEntry },
	outside_agents: { ProcEntry },
	suspects: { ProcEntry },
	top_procs: { ProcEntry },
	top_cpu_procs: { ProcEntry },
	ports: { PortEntry },
	compose: { ComposeTarget },
}

local SAMPLE_SCRIPT = [=[
import json, os, sys, time

PROTECTED = {
    "zeron", "zeron-engine", "systemd", "kwin_wayland", "plasmashell",
    "dbus-daemon", "dbus-broker", "pipewire", "wireplumber", "fcitx5",
    "sddm", "init", "kded6", "xdg-desktop-portal", "dockerd", "containerd"
}

SYSTEM_PORT_PROCS = {
    "clash-verge", "verge-mihomo", "mihomo", "zeron", "zeron-engine",
    "sshd", "systemd", "cupsd", "avahi-daemon", "kded6", "kwin_wayland",
    "plasmashell", "fcitx5", "dbus-daemon", "pipewire", "wireplumber",
    "orca-ide", "delta", "chrome", "chromium", "firefox", "wechat"
}

AGENT_CLIS = ("claude", "codex", "opencode", "cursor-agent", "aider", "goose", "amp", "gemini")
DEV_ORPHAN_PROCS = {"node", "bun", "deno", "vite", "tsc", "esbuild", "webpack", "next", "tsx", "python", "python3", "uvicorn"}

AI_FAMILIES = [
    ("Zeron", ("zeron",)),
    ("Orca", ("orca-ide", "stably-orca")),
    ("Delta", ("delta",)),
    ("Zed", ("zed-editor", "zed")),
    ("Codex", ("codex",)),
    ("Claude Code", ("claude",)),
    ("OpenCode", ("opencode",)),
    ("Antigravity", ("antigravity",)),
    ("Docker", ("dockerd", "containerd", "docker")),
    ("Node.js", ("node", "bun", "deno")),
    ("Python", ("python", "python3", "uvicorn", "uv")),
    ("Rust / Cargo", ("rust-analyzer", "cargo", "rustc")),
    ("Browser", ("chrome", "chromium", "firefox", "brave")),
    ("Clash Verge", ("clash-verge", "verge-mihomo", "mihomo")),
    ("WeChat", ("wechat",)),
]

def read_cpu_all():
    agg = None
    cores = []
    with open("/proc/stat", "r") as f:
        for line in f:
            if not line.startswith("cpu"):
                break
            parts = line.split()
            nums = [int(x) for x in parts[1:]]
            idle = nums[3] + (nums[4] if len(nums) > 4 else 0)
            tot = sum(nums)
            if parts[0] == "cpu":
                agg = (tot, idle)
            else:
                cores.append((tot, idle))
    return agg, cores

def read_temps():
    best = {}
    hw = "/sys/class/hwmon"
    if os.path.isdir(hw):
        for name in os.listdir(hw):
            d = os.path.join(hw, name)
            try:
                sensor = open(os.path.join(d, "name")).read().strip().lower()
                val = round(int(open(os.path.join(d, "temp1_input")).read().strip()) / 1000.0, 1)
                best[sensor] = val
            except Exception:
                pass
    cpu_t = next((best[k] for k in ("k10temp", "coretemp", "zenpower", "acpitz") if k in best), None)
    return cpu_t, best.get("amdgpu"), best.get("nvme")

def read_battery():
    ps = "/sys/class/power_supply"
    if not os.path.isdir(ps):
        return None, None, None
    for name in os.listdir(ps):
        if not name.startswith("BAT"):
            continue
        d = os.path.join(ps, name)
        try:
            cap = int(open(os.path.join(d, "capacity")).read().strip())
            status = open(os.path.join(d, "status")).read().strip()
            watts = None
            pw = os.path.join(d, "power_now")
            if os.path.isfile(pw):
                w = int(open(pw).read().strip()) / 1e6
                if w > 0.1:
                    watts = round(w, 1)
            return cap, status, watts
        except Exception:
            pass
    return None, None, None

def read_net_bytes():
    rx, tx = 0, 0
    try:
        with open("/proc/net/dev", "r") as f:
            for line in f:
                if ":" not in line:
                    continue
                iface, rest = line.split(":", 1)
                iface = iface.strip()
                if iface == "lo" or iface.startswith(("docker", "veth", "br-", "tun", "Mihomo", "mihomo", "tailscale")):
                    continue
                cols = rest.split()
                if len(cols) >= 9:
                    rx += int(cols[0])
                    tx += int(cols[8])
    except Exception:
        pass
    return rx, tx

def read_disk_sectors():
    sec = 0
    try:
        with open("/proc/diskstats", "r") as f:
            for line in f:
                cols = line.split()
                if len(cols) >= 10 and cols[2] in ("nvme0n1", "sda", "vda"):
                    sec += int(cols[5]) + int(cols[9])
    except Exception:
        pass
    return sec

def parse_hex_ip(hex_ip, ipv6=False):
    if not ipv6:
        b = bytes.fromhex(hex_ip)
        ip = ".".join(str(x) for x in reversed(b))
        return "127.0.0.1" if ip in ("0.0.0.0", "127.0.0.1") else ip
    if hex_ip in ("0" * 32, "0" * 24 + "01000000", "0" * 31 + "1"):
        return "127.0.0.1"
    return "::1"

inodes = {}
for path, ipv6 in (("/proc/net/tcp", False), ("/proc/net/tcp6", True)):
    if not os.path.exists(path):
        continue
    try:
        with open(path, "r") as f:
            next(f, None)
            for line in f:
                parts = line.split()
                if len(parts) < 10 or parts[3] != "0A":
                    continue
                local_ip, local_port = parts[1].split(":")
                port = int(local_port, 16)
                inode = parts[9]
                if inode != "0":
                    inodes[inode] = (port, parse_hex_ip(local_ip, ipv6))
    except Exception:
        pass

cache_path = f"/tmp/zeron-dev-ops-{os.getuid()}.json"
prev = None
try:
    with open(cache_path, "r") as f:
        prev = json.load(f)
except Exception:
    prev = None

now_ts = time.time()
agg_now, cores_now = read_cpu_all()
rx_now, tx_now = read_net_bytes()
disk_now = read_disk_sectors()

if not prev or (now_ts - prev.get("ts", 0)) > 60 or agg_now[0] <= prev.get("total", 0):
    a0, c0 = agg_now, cores_now
    time.sleep(0.12)
    agg_now, cores_now = read_cpu_all()
    dt_total = max(1, agg_now[0] - a0[0])
    dt_idle = max(0, agg_now[1] - a0[1])
    prev_cores = c0
    prev_procs = {}
    net_rx_kbps, net_tx_kbps, disk_rw_mbs = 0.0, 0.0, 0.0
else:
    dt_total = max(1, agg_now[0] - prev["total"])
    dt_idle = max(0, agg_now[1] - prev["idle"])
    prev_cores = prev.get("cores", [])
    prev_procs = prev.get("procs", {})
    dt_sec = max(0.2, now_ts - prev["ts"])
    net_rx_kbps = round(max(0, rx_now - prev.get("rx", rx_now)) / 1024.0 / dt_sec, 1)
    net_tx_kbps = round(max(0, tx_now - prev.get("tx", tx_now)) / 1024.0 / dt_sec, 1)
    disk_rw_mbs = round(max(0, disk_now - prev.get("disk", disk_now)) * 512.0 / (1024.0 * 1024.0) / dt_sec, 2)

cpu_pct = round(max(0.0, min(100.0, 100.0 * (dt_total - dt_idle) / dt_total)), 1)
per_core = []
for i, (ct, ci) in enumerate(cores_now):
    if i < len(prev_cores):
        dct = max(1, ct - prev_cores[i][0])
        dci = max(0, ci - prev_cores[i][1])
        per_core.append(round(max(0.0, min(100.0, 100.0 * (dct - dci) / dct))))
    else:
        per_core.append(round(cpu_pct))

cpu_cores = len(cores_now) or (os.cpu_count() or 1)
cpu_temp_c, gpu_temp_c, nvme_temp_c = read_temps()
bat_pct, bat_status, bat_watts = read_battery()

mem = {}
with open("/proc/meminfo", "r") as f:
    for line in f:
        k, v = line.split(":", 1)
        mem[k.strip()] = int(v.strip().split()[0])

ram_total_kb = mem.get("MemTotal", 1)
ram_avail_kb = mem.get("MemAvailable", mem.get("MemFree", 0))
ram_used_kb = max(0, ram_total_kb - ram_avail_kb)
swap_total_kb = mem.get("SwapTotal", 0)
swap_free_kb = mem.get("SwapFree", 0)
swap_used_kb = max(0, swap_total_kb - swap_free_kb)
ram_pct = round(100.0 * ram_used_kb / max(1, ram_total_kb))
swap_pct = round(100.0 * swap_used_kb / max(1, swap_total_kb)) if swap_total_kb > 0 else 0

with open("/proc/loadavg", "r") as f:
    load1 = f.read().split()[0]

boot_uptime = 0.0
try:
    boot_uptime = float(open("/proc/uptime").read().split()[0])
except Exception:
    pass
hz = os.sysconf("SC_CLK_TCK")
page_size = os.sysconf("SC_PAGE_SIZE")

pid_info = {}
zeron_roots = set()
my_uid = os.getuid()

for entry in os.scandir("/proc"):
    if not entry.name.isdigit():
        continue
    pid = int(entry.name)
    try:
        st_stat = os.stat(entry.path)
        st = open(os.path.join(entry.path, "stat")).read()
        rp = st.rfind(")")
        fields = st[rp + 2:].split()
        ppid = int(fields[1])
        proc_jiffies = int(fields[11]) + int(fields[12])
        start_ticks = int(fields[19])
        mb = (int(open(os.path.join(entry.path, "statm")).read().split()[1]) * page_size) / (1024 * 1024)
        comm = open(os.path.join(entry.path, "comm")).read().strip()
        cmd = open(os.path.join(entry.path, "cmdline"), "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore").strip()
        try:
            cwd = os.readlink(os.path.join(entry.path, "cwd"))
        except OSError:
            cwd = ""
        matched_ports = []
        if inodes and st_stat.st_uid == my_uid:
            try:
                for fd in os.scandir(os.path.join(entry.path, "fd")):
                    try:
                        target = os.readlink(fd.path)
                    except OSError:
                        continue
                    if target.startswith("socket:[") and target.endswith("]"):
                        ino = target[8:-1]
                        if ino in inodes:
                            matched_ports.append(inodes[ino])
            except OSError:
                pass
        pid_info[pid] = (ppid, proc_jiffies, start_ticks, mb, comm, cmd, cwd, st_stat.st_uid == my_uid, matched_ports)
        if comm in ("zeron", "zeron-engine"):
            zeron_roots.add(pid)
    except Exception:
        continue

def in_zeron_tree(pid):
    cur = pid
    for _ in range(12):
        if cur in zeron_roots:
            return True
        info = pid_info.get(cur)
        if not info or info[0] <= 1 or info[0] == cur:
            return False
        cur = info[0]
    return False

groups = {}
procs = []
outside_agents = []
suspects = []
seen_ports = {}
cur_procs = {}
ai_total_mb = 0.0

for pid, (ppid, proc_jiffies, start_ticks, mb, comm, cmd, cwd, owned, matched_ports) in pid_info.items():
    cur_procs[str(pid)] = proc_jiffies
    pcpu = 0.0
    if str(pid) in prev_procs and dt_total > 0:
        dj = max(0, proc_jiffies - prev_procs[str(pid)])
        pcpu = round(min(100.0 * cpu_cores, 100.0 * cpu_cores * dj / dt_total), 1)

    low_comm = comm.lower()
    low_cmd = cmd.lower()

    if matched_ports:
        is_sys_port = low_comm in SYSTEM_PORT_PROCS
        for port, host in matched_ports:
            key = (pid, port)
            if key not in seen_ports:
                seen_ports[key] = {
                    "port": port,
                    "host": host,
                    "pid": pid,
                    "proc": comm,
                    "cwd": cwd,
                    "cmd": (cmd or comm)[:160],
                    "mb": round(mb, 1),
                    "cpu": pcpu,
                    "is_system": is_sys_port or port >= 32768,
                }

    if mb < 2.0 and pcpu < 0.5:
        continue

    is_protected = (low_comm in PROTECTED) or (pid <= 10) or (not owned)
    age_min = max(0, int((boot_uptime - (start_ticks / hz)) / 60)) if boot_uptime > 0 else 0

    fam = None
    for label, keys in AI_FAMILIES:
        for k in keys:
            if low_comm == k or low_comm.startswith(k) or (len(k) >= 5 and k in low_cmd):
                fam = label
                break
        if fam:
            break
    if fam:
        g = groups.setdefault(fam, {"name": fam, "procs": 0, "mb": 0.0, "cpu": 0.0})
        g["procs"] += 1
        g["mb"] += mb
        g["cpu"] += pcpu
        if fam not in ("Browser", "WeChat", "Clash Verge"):
            ai_total_mb += mb

    item = {
        "pid": pid,
        "name": comm,
        "mb": round(mb, 1),
        "cpu": pcpu,
        "cmd": (cmd or comm)[:160],
        "cwd": cwd,
        "age_min": age_min,
        "protected": is_protected,
    }
    procs.append(item)

    if owned and not is_protected:
        is_agent_cli = any(low_comm == a or low_comm.startswith(a + "-") for a in AGENT_CLIS)
        if is_agent_cli and not in_zeron_tree(pid):
            oa = dict(item)
            oa["reason"] = "Outside Zeron"
            outside_agents.append(oa)

        cwd_gone = (cwd != "" and ("(deleted)" in cwd or not os.path.isdir(cwd)))
        if cwd_gone and (low_comm in DEV_ORPHAN_PROCS or is_agent_cli):
            s = dict(item)
            s["reason"] = "Working directory deleted"
            suspects.append(s)
        elif ppid == 1 and (low_comm in DEV_ORPHAN_PROCS or is_agent_cli) and mb >= 25.0:
            s = dict(item)
            s["reason"] = "Orphaned (parent gone)"
            suspects.append(s)
        elif pcpu >= 85.0 and low_comm not in ("chrome", "chromium", "firefox"):
            s = dict(item)
            s["reason"] = f"High CPU ({pcpu}%)"
            suspects.append(s)

if ram_pct >= 90 or (ram_pct >= 85 and swap_pct >= 35):
    health, health_level = "critical", 5
elif ram_pct >= 80 or swap_pct >= 25:
    health, health_level = "strained", 4
elif cpu_pct >= 65:
    health, health_level = "busy", 3
elif cpu_pct < 10 and ram_pct < 60:
    health, health_level = "idle", 1
else:
    health, health_level = "healthy", 2

compose_files = []
seen_cwds = set()
for c in sys.argv[1:]:
    if not c or c in seen_cwds or not os.path.isdir(c):
        continue
    seen_cwds.add(c)
    for name in ("compose.dev.yaml", "compose.dev.yml", "compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml"):
        if os.path.isfile(os.path.join(c, name)):
            compose_files.append({"cwd": c, "file": name, "name": os.path.basename(c.rstrip("/")) or c})
            break

try:
    tmp = cache_path + ".tmp"
    with open(tmp, "w") as f:
        json.dump({
            "ts": now_ts, "total": agg_now[0], "idle": agg_now[1],
            "cores": cores_now, "procs": cur_procs,
            "rx": rx_now, "tx": tx_now, "disk": disk_now
        }, f)
    os.replace(tmp, cache_path)
except Exception:
    pass

ai_groups = sorted(
    [{"name": g["name"], "procs": g["procs"], "mb": round(g["mb"], 1), "cpu": round(g["cpu"], 1)} for g in groups.values()],
    key=lambda x: x["mb"],
    reverse=True,
)
top_procs = sorted(procs, key=lambda x: x["mb"], reverse=True)[:30]
top_cpu_procs = sorted(procs, key=lambda x: (x["cpu"], x["mb"]), reverse=True)[:30]
outside_agents.sort(key=lambda x: x["mb"], reverse=True)
suspects.sort(key=lambda x: (x["mb"], x["cpu"]), reverse=True)
ports = sorted(seen_ports.values(), key=lambda x: (x["is_system"], x["port"], x["pid"]))

print(json.dumps({
    "health": health,
    "health_level": health_level,
    "cpu_pct": cpu_pct,
    "cpu_cores": cpu_cores,
    "per_core": per_core,
    "cpu_temp_c": cpu_temp_c,
    "gpu_temp_c": gpu_temp_c,
    "nvme_temp_c": nvme_temp_c,
    "bat_pct": bat_pct,
    "bat_status": bat_status,
    "bat_watts": bat_watts,
    "net_rx_kbps": net_rx_kbps,
    "net_tx_kbps": net_tx_kbps,
    "disk_rw_mbs": disk_rw_mbs,
    "ram_used_mb": round(ram_used_kb / 1024, 1),
    "ram_total_mb": round(ram_total_kb / 1024, 1),
    "ram_avail_mb": round(ram_avail_kb / 1024, 1),
    "ram_pct": ram_pct,
    "swap_used_mb": round(swap_used_kb / 1024, 1),
    "swap_total_mb": round(swap_total_kb / 1024, 1),
    "swap_pct": swap_pct,
    "load1": load1,
    "ai_total_mb": round(ai_total_mb, 1),
    "ai_groups": ai_groups,
    "outside_agents": outside_agents[:15],
    "suspects": suspects[:15],
    "top_procs": top_procs,
    "top_cpu_procs": top_cpu_procs,
    "ports": ports,
    "compose": compose_files,
}))
]=]

local ALERT_COOLDOWN = 300
local WAIT_ALERT_SECONDS = 600
local MAX_HISTORY = 48

local function extract_first_port(ports_str: string): number?
	local p = string.match(ports_str, ":(%d+)%->")
	return if p then tonumber(p) else nil
end

local function extract_compose_project(labels: string?): string
	if not labels or labels == "" then
		return ""
	end
	return string.match(labels, "com%.docker%.compose%.project=([^,]+)") or ""
end

return function(zeron: any)
	local snap = ui.state("dev_ops.snap", nil :: Snapshot?)
	local history = ui.state("dev_ops.history", {} :: { HistoryPoint })
	local containers = ui.state("dev_ops.containers", {} :: { ContainerEntry })
	local docker_error = ui.state("dev_ops.docker_error", nil :: string?)
	local busy = ui.state("dev_ops.busy", false)
	local last_at = ui.state("dev_ops.last_at", 0)
	local confirm_pid = ui.state("dev_ops.confirm_pid", nil :: number?)
	local force_pids = ui.state("dev_ops.force_pids", {} :: { [number]: boolean })

	local sampling = false
	local scanning_docker = false
	local tick_n = 0
	local last_alert = 0
	local wait_since: { [string]: number } = {}
	local wait_notified: { [string]: boolean } = {}

	local function fmt_gb(mb: number): string
		return string.format("%.1f", mb / 1024)
	end

	local function collect_session_cwds(): { string }
		local list: { string } = {}
		local seen: { [string]: boolean } = {}
		for _, s in zeron.sessions() do
			if type(s) == "table" and type(s.cwd) == "string" and s.cwd ~= "" and not seen[s.cwd] then
				seen[s.cwd] = true
				table.insert(list, s.cwd)
			end
		end
		return list
	end

	local function check_alerts(data: Snapshot)
		local now = os.time()
		if zeron.setting("alert_high_ram"):peek() ~= false then
			if (data.health == "critical" or data.ram_pct >= 85) and (now - last_alert) >= ALERT_COOLDOWN then
				last_alert = now
				local top = "unknown"
				if #data.ai_groups > 0 then
					top = `{data.ai_groups[1].name} ({math.floor(data.ai_groups[1].mb)} MB)`
				elseif #data.top_procs > 0 then
					top = `{data.top_procs[1].name} ({math.floor(data.top_procs[1].mb)} MB)`
				end
				zeron.notify({
					title = zeron.s("board.alert_title", { health = zeron.s(`health.{data.health}`), pct = data.ram_pct }),
					body = zeron.s("board.alert_body", {
						used = fmt_gb(data.ram_used_mb),
						total = fmt_gb(data.ram_total_mb),
						swap = fmt_gb(data.swap_used_mb),
						top = top,
					}),
				})
			end
		end

		if zeron.setting("alert_waiting_sessions"):peek() ~= false then
			for id, s in zeron.sessions() do
				if type(s) == "table" and s.status == "waiting" then
					if not wait_since[id] then
						wait_since[id] = now
						wait_notified[id] = false
					elseif not wait_notified[id] and (now - wait_since[id]) >= WAIT_ALERT_SECONDS then
						wait_notified[id] = true
						zeron.notify({
							title = zeron.s("board.wait_alert_title"),
							body = zeron.s("board.wait_alert_body", {
								title = tostring(s.title or id),
								mins = math.floor((now - wait_since[id]) / 60),
							}),
							session = id,
						})
					end
				else
					wait_since[id] = nil
					wait_notified[id] = nil
				end
			end
		end
	end

	local function push_history(data: Snapshot)
		local prev = history:peek() or {}
		local next_hist: { HistoryPoint } = {}
		local start_i = if #prev >= MAX_HISTORY then (#prev - MAX_HISTORY + 2) else 1
		for i = start_i, #prev do
			table.insert(next_hist, prev[i])
		end
		local ai_pct = math.clamp(math.floor(100 * data.ai_total_mb / math.max(1, data.ram_total_mb) + 0.5), 0, 100)
		table.insert(next_hist, {
			ts = tostring(os.date("%H:%M:%S")),
			cpu_pct = data.cpu_pct or 0,
			ram_pct = data.ram_pct,
			ai_pct = ai_pct,
			net_rx = data.net_rx_kbps or 0,
			net_tx = data.net_tx_kbps or 0,
		})
		history:set(next_hist)
	end

	local function refresh_system()
		if sampling then
			return
		end
		sampling = true
		local args = { "-c", SAMPLE_SCRIPT }
		for _, c in collect_session_cwds() do
			table.insert(args, c)
		end
		zeron.run("python3", args, { timeout = 8 }):after(function(r: any)
			sampling = false
			if type(r) == "table" and r.status == 0 and type(r.stdout) == "string" then
				local ok, decoded = pcall(ui.json.decode, r.stdout)
				if ok and type(decoded) == "table" and type(decoded.ram_pct) == "number" then
					local data = decoded :: Snapshot
					snap:set(data)
					push_history(data)
					last_at:set(os.time())
					check_alerts(data)
				end
			end
		end, function(_err: any)
			sampling = false
		end)
	end

	local function refresh_docker()
		if scanning_docker then
			return
		end
		scanning_docker = true
		zeron.run("docker", { "ps", "-a", "--no-trunc", "--format", "{{json .}}" }, { timeout = 8 }):after(function(r: any)
			scanning_docker = false
			if type(r) == "table" and r.status == 0 and type(r.stdout) == "string" then
				local out: { ContainerEntry } = {}
				for line in string.gmatch(r.stdout, "[^\r\n]+") do
					local ok, item = pcall(ui.json.decode, line)
					if ok and type(item) == "table" then
						local pstr = tostring(item.Ports or "")
						table.insert(out, {
							id = tostring(item.ID or ""),
							name = tostring(item.Names or ""),
							image = tostring(item.Image or ""),
							state = string.lower(tostring(item.State or "")),
							status = tostring(item.Status or ""),
							ports = pstr,
							first_port = extract_first_port(pstr),
							project = extract_compose_project(item.Labels),
						})
					end
				end
				table.sort(out, function(a, b)
					local ar = if a.state == "running" then 0 else 1
					local br = if b.state == "running" then 0 else 1
					if ar ~= br then
						return ar < br
					end
					return string.lower(a.name) < string.lower(b.name)
				end)
				containers:set(out)
				docker_error:set(nil)
			else
				local err = if type(r) == "table" and type(r.stderr) == "string" and r.stderr ~= "" then r.stderr else "docker unavailable"
				docker_error:set(err)
			end
		end, function(err: any)
			scanning_docker = false
			docker_error:set(tostring(err))
		end)
	end

	local function refresh()
		refresh_system()
		refresh_docker()
	end

	local function visible_ports(): { PortEntry }
		local s = snap:get()
		if not s or type(s.ports) ~= "table" then
			return {}
		end
		local show_sys = zeron.setting("show_system_ports"):get() == true
		local out: { PortEntry } = {}
		for _, p in s.ports do
			if show_sys or not p.is_system then
				table.insert(out, p)
			end
		end
		return out
	end

	local function ports_for_cwd(cwd: string?): { PortEntry }
		if not cwd or cwd == "" then
			return {}
		end
		local norm = string.gsub(cwd, "/+$", "")
		local out: { PortEntry } = {}
		for _, p in visible_ports() do
			if p.cwd ~= "" then
				local pcwd = string.gsub(p.cwd, "/+$", "")
				if pcwd == norm or string.sub(pcwd, 1, #norm + 1) == norm .. "/" then
					table.insert(out, p)
				end
			end
		end
		return out
	end

	local function request_stop(pid: number)
		local forced = (force_pids:peek() or {})[pid] == true
		if forced then
			busy:set(true)
			zeron.run("kill", { "-KILL", tostring(pid) }, { timeout = 5 }):after(function(r: any)
				busy:set(false)
				local fm = table.clone(force_pids:peek() or {})
				fm[pid] = nil
				force_pids:set(fm)
				confirm_pid:set(nil)
				if type(r) == "table" and r.status == 0 then
					zeron.toast(zeron.s("board.killed_pid", { pid = pid }))
					ui.after(400, refresh_system)
				else
					local msg = if type(r) == "table" and r.stderr then tostring(r.stderr) else "failed"
					zeron.toast(zeron.s("board.action_failed", { err = msg }))
				end
			end, function(err: any)
				busy:set(false)
				zeron.toast(zeron.s("board.action_failed", { err = tostring(err) }))
			end)
			return
		end

		if confirm_pid:peek() ~= pid then
			confirm_pid:set(pid)
			ui.after(5000, function()
				if confirm_pid:peek() == pid then
					confirm_pid:set(nil)
				end
			end)
			return
		end

		confirm_pid:set(nil)
		busy:set(true)
		zeron.run("kill", { "-TERM", tostring(pid) }, { timeout = 5 }):after(function(r: any)
			busy:set(false)
			if type(r) == "table" and r.status == 0 then
				zeron.toast(zeron.s("board.stopped_pid", { pid = pid }))
				ui.after(500, refresh_system)
				ui.after(3000, function()
					local s = snap:peek()
					if not s then
						return
					end
					local alive = false
					for _, list in { s.top_procs, s.outside_agents or {}, s.ports or {} } do
						for _, p in list do
							if p.pid == pid then
								alive = true
								break
							end
						end
						if alive then
							break
						end
					end
					if alive then
						local fm = table.clone(force_pids:peek() or {})
						fm[pid] = true
						force_pids:set(fm)
					end
				end)
			else
				local msg = if type(r) == "table" and r.stderr then tostring(r.stderr) else "failed"
				zeron.toast(zeron.s("board.action_failed", { err = msg }))
			end
		end, function(err: any)
			busy:set(false)
			zeron.toast(zeron.s("board.action_failed", { err = tostring(err) }))
		end)
	end

	local function docker_action(action: string, name: string)
		busy:set(true)
		zeron.run("docker", { action, name }, { timeout = 30 }):after(function(r: any)
			busy:set(false)
			if type(r) == "table" and r.status == 0 then
				zeron.toast(zeron.s("board.docker_done", { action = action, name = name }))
				refresh()
			else
				local msg = if type(r) == "table" and r.stderr then tostring(r.stderr) else "failed"
				zeron.toast(zeron.s("board.action_failed", { err = msg }))
			end
		end, function(err: any)
			busy:set(false)
			zeron.toast(zeron.s("board.action_failed", { err = tostring(err) }))
		end)
	end

	local function compose_action(target: ComposeTarget, action: string)
		busy:set(true)
		local args = if action == "up" then { "compose", "-f", target.file, "up", "-d" } else { "compose", "-f", target.file, "down" }
		zeron.run("docker", args, { cwd = target.cwd, timeout = 90 }):after(function(r: any)
			busy:set(false)
			if type(r) == "table" and r.status == 0 then
				zeron.toast(zeron.s("board.compose_done", { action = action }))
				refresh()
			else
				local msg = if type(r) == "table" and r.stderr then tostring(r.stderr) else "failed"
				zeron.toast(zeron.s("board.action_failed", { err = msg }))
			end
		end, function(err: any)
			busy:set(false)
			zeron.toast(zeron.s("board.action_failed", { err = tostring(err) }))
		end)
	end

	local function ask_ai_process(p: any)
		local prompt = `What is this process on my Linux machine, and is it safe to stop?\n- Name: {p.name or p.proc} (PID {p.pid})\n- Memory: {p.mb or 0} MB · CPU: {p.cpu or 0}%\n- CWD: {if p.cwd and p.cwd ~= "" then p.cwd else "unknown"}\n- Command: {p.cmd or ""}`
		zeron.compose(prompt)
		zeron.toast(zeron.s("board.what_sent", { name = p.name or p.proc, pid = p.pid }))
	end

	local function ask_ai_cleanup()
		local s = snap:peek()
		if not s then
			return
		end
		local lines: { string } = {
			"Please inspect these suspect / stray processes on my machine, explain what each one is, and propose a safe cleanup list (do NOT kill anything until I confirm):",
		}
		for _, p in (s.outside_agents or {}) do
			table.insert(lines, `- [Outside Agent] PID {p.pid} {p.name} · {p.mb} MB · CPU {p.cpu}% · {p.cmd}`)
		end
		for _, p in (s.suspects or {}) do
			table.insert(lines, `- [{p.reason or "Suspect"}] PID {p.pid} {p.name} · {p.mb} MB · CPU {p.cpu}% · cwd={p.cwd} · {p.cmd}`)
		end
		zeron.compose(table.concat(lines, "\n"))
		zeron.toast(zeron.s("board.ask_ai_sent"))
	end

	refresh()
	ui.every(5000, function()
		if zeron.window(true).shown then
			tick_n += 1
			refresh_system()
			if tick_n % 2 == 0 then
				refresh_docker()
			end
		end
	end)

	return {
		snap = snap,
		history = history,
		containers = containers,
		docker_error = docker_error,
		busy = busy,
		last_at = last_at,
		confirm_pid = confirm_pid,
		force_pids = force_pids,
		fmt_gb = fmt_gb,
		refresh = refresh,
		visible_ports = visible_ports,
		ports_for_cwd = ports_for_cwd,
		request_stop = request_stop,
		docker_action = docker_action,
		compose_action = compose_action,
		ask_ai_process = ask_ai_process,
		ask_ai_cleanup = ask_ai_cleanup,
	}
end
