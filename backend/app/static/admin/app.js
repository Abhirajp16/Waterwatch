/* WaterWatch admin dashboard - vanilla JS, talks to the FastAPI backend. */
(() => {
  "use strict";

  const API = "/api";
  const STATUSES = ["Submitted", "Under Review", "In Progress", "Citizen Confirmed", "Resolved", "Rejected"];
  const STATUS_COLOR = {
    Submitted: "#64798d",
    "Under Review": "#f2a33c",
    "In Progress": "#1565c0",
    "Citizen Confirmed": "#7b1fa2",
    Resolved: "#2e9e5b",
    Rejected: "#e5484d",
  };
  // Statuses that still need an admin decision
  const PENDING_STATUSES = ["Submitted", "Under Review", "In Progress", "Citizen Confirmed"];

  const state = {
    token: sessionStorage.getItem("ww_token") || null,
    admin: null,
    view: "overview",
    reports: [],
    filtered: [],
    categories: [],
    departments: [],
    page: 1,
    perPage: 12,
    filters: { status: "", category: "", department: "", verified: "", q: "" },
  };

  // ------------------------------------------------------------ helpers
  const $ = (sel, root = document) => root.querySelector(sel);
  const esc = (s) =>
    String(s ?? "").replace(/[&<>"']/g, (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])
    );

  function toast(msg, err = false) {
    const el = $("#toast");
    el.textContent = msg;
    el.classList.toggle("err", err);
    el.classList.remove("hidden");
    clearTimeout(toast._t);
    toast._t = setTimeout(() => el.classList.add("hidden"), 2600);
  }

  async function api(path, opts = {}) {
    const headers = { "Content-Type": "application/json", ...(opts.headers || {}) };
    if (state.token) headers.Authorization = `Bearer ${state.token}`;
    let res;
    try {
      res = await fetch(API + path, { ...opts, headers });
    } catch {
      throw new Error("Cannot reach the API server. Is the backend running?");
    }
    if (res.status === 401 && path !== "/auth/login" && path !== "/auth/register") {
      // A protected call was rejected -> the stored token is no longer valid.
      logout(false);
      throw new Error("Session expired - please log in again.");
    }
    const text = await res.text();
    let body = null;
    try { body = text ? JSON.parse(text) : null; } catch { /* not json */ }
    if (!res.ok) {
      const detail = body && body.detail;
      throw new Error(
        typeof detail === "string"
          ? detail
          : Array.isArray(detail)
          ? detail.map((d) => d.msg).join(", ")
          : `Request failed (${res.status})`
      );
    }
    return body;
  }

  const fmtDate = (iso) => {
    if (!iso) return "-";
    try {
      return new Date(iso).toLocaleString(undefined, {
        day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit",
      });
    } catch { return iso; }
  };
  const badge = (s) => `<span class="badge badge-${s.replace(/ /g, "-")}">${esc(s)}</span>`;
  const initials = (n) =>
    n.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join("") || "?";

  function loadingBlock(label = "Loading…") {
    return `<div class="loading"><div class="spinner"></div>${esc(label)}</div>`;
  }
  function emptyBlock(title, sub) {
    return `<div class="empty"><div class="big">🔍</div><h3>${esc(title)}</h3><p>${esc(sub)}</p></div>`;
  }

  // ------------------------------------------------------------- auth
  async function login(email, password) {
    const body = await api("/auth/login", {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
    if (body.user && body.user.role !== "admin") {
      throw new Error("This account is not an administrator.");
    }
    state.token = body.access_token;
    sessionStorage.setItem("ww_token", state.token);
    await loadAdmin();
    showApp();
  }

  async function loadAdmin() {
    state.admin = await api("/admin/me");
    $("#admin-name").textContent = `${state.admin.full_name} · ${state.admin.title || "Administrator"}`;
  }

  function logout(callApi = true) {
    state.token = null;
    state.admin = null;
    sessionStorage.removeItem("ww_token");
    if (callApi) api("/auth/logout", { method: "POST" }).catch(() => {});
    $("#app-view").classList.add("hidden");
    $("#login-view").classList.remove("hidden");
    $("#login-password").value = "";
  }

  function showApp() {
    $("#login-view").classList.add("hidden");
    $("#app-view").classList.remove("hidden");
    route();
  }

  // ------------------------------------------------------------ router
  function route() {
    const hash = (location.hash || "#/overview").replace("#/", "");
    const view = ["overview", "reports", "users", "departments"].includes(hash)
      ? hash
      : "overview";
    state.view = view;

    document.querySelectorAll(".nav-item").forEach((a) =>
      a.classList.toggle("active", a.dataset.view === view)
    );
    const titles = { overview: "Overview", reports: "Reports", users: "Citizens", departments: "Departments" };
    $("#page-title").textContent = titles[view];
    $("#sidebar")?.classList.remove("open");

    if (view === "overview") renderOverview();
    else if (view === "reports") renderReports();
    else if (view === "users") renderUsers();
    else renderDepartments();
  }

  // ---------------------------------------------------------- overview
  async function renderOverview() {
    const c = $("#content");
    c.innerHTML = `
      <div class="stat-grid" id="stats">
        ${[1,2,3,4].map(() => `<div class="stat-card"><div class="skeleton" style="width:46px;height:46px"></div>
          <div style="flex:1"><div class="skeleton" style="height:24px;width:60%"></div>
          <div class="skeleton" style="height:12px;width:80%;margin-top:7px"></div></div></div>`).join("")}
      </div>
      <div class="chart-grid">
        <div class="card"><div class="card-head"><h2>Reports over time</h2></div><div class="card-body" id="trend">${loadingBlock("Loading trend…")}</div></div>
        <div class="card"><div class="card-head"><h2>By category</h2></div><div class="card-body" id="cat">${loadingBlock("Loading…")}</div></div>
      </div>
      <div class="chart-grid">
        <div class="card"><div class="card-head"><h2>Status breakdown</h2></div><div class="card-body" id="status">${loadingBlock("Loading…")}</div></div>
        <div class="card"><div class="card-head"><h2>Hotspots · top areas</h2></div><div class="card-body" id="locs">${loadingBlock("Loading…")}</div></div>
      </div>
      <div class="card"><div class="card-head"><h2>Latest reports</h2><span class="spacer" style="flex:1"></span>
        <button class="btn btn-sm" id="see-all">View all reports</button></div>
        <div class="table-wrap" id="latest">${loadingBlock("Loading…")}</div></div>`;

    $("#see-all").onclick = () => (location.hash = "#/reports");

    try {
      const [dash, reports, health] = await Promise.all([
        api("/analytics/dashboard?months=12"),
        api("/admin/reports"),
        fetch("/health").then((r) => r.json()).catch(() => ({ database: false })),
      ]);
      state.reports = reports;
      renderStats(dash, reports);
      renderTrend(dash.monthly_trend || []);
      renderCategory(dash.by_category || []);
      renderStatus(dash.by_status || []);
      renderLocations(dash.top_locations || []);
      renderLatest(reports);
      $("#db-badge").textContent = health.database
        ? "● DATABASE CONNECTED"
        : "○ DEMO DATABASE";
    } catch (e) {
      $("#trend").innerHTML = emptyBlock("Could not load analytics", e.message);
      $("#cat").innerHTML = $("#status").innerHTML = $("#locs").innerHTML = $("#latest").innerHTML =
        emptyBlock("Could not load analytics", e.message);
    }
  }

  function renderStats(dash, reports) {
    const s = dash.summary || {};
    const pending = PENDING_STATUSES
      .map((st) => (dash.by_status || []).find((x) => x.status === st)?.count || 0)
      .reduce((a, b) => a + b, 0);
    const avg = s.avg_resolution_hours;
    const cards = [
      { ico: "📋", bg: "#e3f0fd", n: s.total_reports ?? 0, l: "Total reports", sub: `${reports.length} loaded` },
      { ico: "⏳", bg: "#fff4e0", n: pending, l: "Awaiting action", sub: "not yet resolved" },
      { ico: "✅", bg: "#e5f7ec", n: s.resolved_reports ?? 0, l: "Resolved", sub: `${s.rejected_reports ?? 0} rejected` },
      { ico: "👥", bg: "#f0e9fd", n: s.total_users ?? 0, l: "Citizens", sub: `${s.total_confirmations ?? 0} confirmations` },
      { ico: "⏱", bg: "#e0f4f7", n: avg == null ? "—" : Math.round(avg * 10) / 10, l: "Avg resolution", sub: avg == null ? "no data yet" : "hours" },
    ];
    $("#stats").innerHTML = cards
      .map(
        (c) => `<div class="stat-card">
        <div class="stat-ico" style="background:${c.bg}">${c.ico}</div>
        <div><div class="stat-num" data-count="${c.n}">0</div>
        <div class="stat-label">${c.l}</div><div class="stat-sub">${esc(String(c.sub))}</div></div></div>`
      )
      .join("");
    // animated count-up
    document.querySelectorAll(".stat-num[data-count]").forEach((el) => {
      const target = Number(el.dataset.count);
      if (!isFinite(target) || target === 0) { el.textContent = el.dataset.count; return; }
      const t0 = performance.now();
      const step = (t) => {
        const p = Math.min((t - t0) / 700, 1);
        el.textContent = Math.round(target * (1 - Math.pow(1 - p, 3)));
        if (p < 1) requestAnimationFrame(step);
        else el.textContent = el.dataset.count;
      };
      requestAnimationFrame(step);
    });
  }

  function renderTrend(rows) {
    const box = $("#trend");
    if (!rows.length) { box.innerHTML = emptyBlock("No trend data yet", "Reports will appear here."); return; }
    const W = 560, H = 210, PL = 34, PR = 12, PT = 14, PB = 30;
    const max = Math.max(...rows.map((r) => r.count), 1);
    const x = (i) => PL + (i * (W - PL - PR)) / Math.max(rows.length - 1, 1);
    const y = (v) => PT + (1 - v / max) * (H - PT - PB);
    const pts = rows.map((r, i) => `${x(i).toFixed(1)},${y(r.count).toFixed(1)}`);
    const area = `${PL},${y(0)} ${pts.join(" ")} ${x(rows.length - 1)},${y(0)}`;
    const ticks = [0, Math.round(max / 2), max];
    box.innerHTML = `<svg class="chart" viewBox="0 0 ${W} ${H}" role="img" aria-label="Monthly report trend">
      ${ticks.map((t) => `<line class="grid-line" x1="${PL}" y1="${y(t)}" x2="${W - PR}" y2="${y(t)}"/>
        <text class="axis-text" x="${PL - 7}" y="${y(t) + 3}" text-anchor="end">${t}</text>`).join("")}
      <polygon class="area" points="${area}"/>
      <polyline class="line" points="${pts.join(" ")}"/>
      ${rows.map((r, i) => `<circle class="dot" cx="${x(i)}" cy="${y(r.count)}" r="4.5">
        <title>${esc(r.month)}: ${r.count} report(s)</title></circle>`).join("")}
      ${rows.map((r, i) =>
        rows.length > 8 && i % 2 ? "" :
        `<text class="axis-text" x="${x(i)}" y="${H - 8}" text-anchor="middle">${esc(r.month.slice(5))}</text>`
      ).join("")}
    </svg>`;
  }

  function renderCategory(rows) {
    const box = $("#cat");
    if (!rows.length) { box.innerHTML = emptyBlock("No categories", "Data will appear here."); return; }
    const max = Math.max(...rows.map((r) => r.count), 1);
    box.innerHTML = rows
      .map(
        (r) => `<div class="bar-row">
        <span class="bar-label"><span class="dot" style="background:${esc(r.color || "#1565c0")}"></span>${esc(r.name)}</span>
        <div class="bar-track"><div class="bar-fill" style="background:${esc(r.color || "#1565c0")}" data-w="${(r.count / max) * 100}"></div></div>
        <span class="bar-count">${r.count}</span></div>`
      )
      .join("");
    requestAnimationFrame(() =>
      box.querySelectorAll(".bar-fill").forEach((b) => (b.style.width = `${b.dataset.w}%`))
    );
  }

  function renderStatus(rows) {
    const box = $("#status");
    if (!rows.length) { box.innerHTML = emptyBlock("No status data", "Data will appear here."); return; }
    const total = rows.reduce((a, b) => a + b.count, 0) || 1;
    let acc = 0;
    const segs = rows.map((r) => {
      const pct = (r.count / total) * 100;
      acc += pct;
      return { ...r, pct, off: acc - pct };
    });
    box.innerHTML = `
      <svg class="chart" viewBox="0 0 200 200" role="img" aria-label="Status breakdown">
        <circle cx="100" cy="100" r="70" fill="none" stroke="#eef4fa" stroke-width="34"/>
        ${segs
          .map(
            (s) => `<circle cx="100" cy="100" r="70" fill="none"
          stroke="${STATUS_COLOR[s.status] || "#1565c0"}" stroke-width="34"
          stroke-dasharray="${(s.pct / 100) * 439.8} 439.8"
          stroke-dashoffset="${-(s.off / 100) * 439.8}"
          transform="rotate(-90 100 100)"><title>${esc(s.status)}: ${s.count}</title></circle>`
          )
          .join("")}
        <text x="100" y="96" text-anchor="middle" font-size="30" font-weight="800" fill="#1a2b3c">${total}</text>
        <text x="100" y="118" text-anchor="middle" font-size="11" fill="#64798d">TOTAL</text>
      </svg>
      <div style="margin-top:8px">
        ${rows
          .map(
            (r) => `<div class="bar-row" style="margin-bottom:7px">
          <span class="bar-label" style="width:auto;flex:1">
            <span class="dot" style="background:${STATUS_COLOR[r.status] || "#1565c0"}"></span>${esc(r.status)}</span>
          <span class="bar-count">${r.count}</span>
          <span class="muted small" style="width:44px;text-align:right">${Math.round((r.count / total) * 100)}%</span></div>`
          )
          .join("")}
      </div>`;
  }

  function renderLocations(rows) {
    const box = $("#locs");
    if (!rows.length) { box.innerHTML = emptyBlock("No hotspot data", "Data will appear here."); return; }
    const max = Math.max(...rows.map((r) => r.count), 1);
    box.innerHTML = rows
      .slice(0, 8)
      .map(
        (r, i) => `<div class="bar-row">
        <span class="bar-label" style="width:26px;font-weight:800;color:#9fb4c7">${i + 1}</span>
        <div class="bar-track" style="height:26px"><div class="bar-fill" style="background:linear-gradient(90deg,#42a5f5,#1565c0)" data-w="${(r.count / max) * 100}">
          <span style="font-size:11px">${esc(r.area)}</span></div></div>
        <span class="bar-count">${r.count}</span></div>`
      )
      .join("");
    requestAnimationFrame(() =>
      box.querySelectorAll(".bar-fill").forEach((b) => (b.style.width = `${b.dataset.w}%`))
    );
  }

  function renderLatest(reports) {
    const box = $("#latest");
    const rows = [...reports]
      .sort((a, b) => (b.created_at || "").localeCompare(a.created_at || ""))
      .slice(0, 8);
    if (!rows.length) { box.innerHTML = emptyBlock("No reports yet", "New citizen reports land here."); return; }
    box.innerHTML = `<table><thead><tr>
      <th>Code</th><th>Problem</th><th>Category</th><th>Status</th><th>Reported</th></tr></thead>
      <tbody>${rows
        .map(
          (r) => `<tr data-id="${r.id}" style="cursor:pointer">
        <td><span class="code">${esc(r.report_code)}</span></td>
        <td class="title-cell">${esc(r.title)}<div class="sub">${esc(r.location_address || "—")}</div></td>
        <td><span class="dot" style="background:${esc(r.category_color || "#1565c0")}"></span>${esc(r.category_name)}</td>
        <td>${badge(r.status)}</td>
        <td class="muted">${fmtDate(r.created_at)}</td></tr>`
        )
        .join("")}</tbody></table>`;
    box.querySelectorAll("tr[data-id]").forEach((tr) =>
      (tr.onclick = () => openReportModal(Number(tr.dataset.id)))
    );
  }

  // ----------------------------------------------------------- reports
  async function renderReports() {
    const c = $("#content");
    c.innerHTML = `
      <div class="card">
        <div class="card-head">
          <div class="filters" style="flex:1">
            <input id="q" placeholder="Search code, title, area…" />
            <select id="f-status"><option value="">All statuses</option>
              ${STATUSES.map((s) => `<option>${s}</option>`).join("")}</select>
            <select id="f-cat"><option value="">All categories</option></select>
            <select id="f-dept"><option value="">All departments</option></select>
            <select id="f-ver"><option value="">Verified & unverified</option>
              <option value="true">Verified only</option><option value="false">Unverified only</option></select>
          </div>
          <button class="btn btn-sm" id="reload">⟳ Refresh</button>
        </div>
        <div class="card-body" style="padding-bottom:0">
          <div class="chip-row" id="chips">
            <button class="chip on" data-s="">All</button>
            ${STATUSES.map((s) => `<button class="chip" data-s="${s}">${s}</button>`).join("")}
          </div>
        </div>
        <div class="table-wrap" id="rtable">${loadingBlock("Loading reports…")}</div>
        <div class="card-body"><div class="pager" id="pager"></div></div>
      </div>`;

    $("#reload").onclick = loadReports;
    $("#q").oninput = debounce(() => { state.filters.q = $("#q").value.trim(); state.page = 1; applyFilters(); }, 250);
    $("#f-status").onchange = (e) => { state.filters.status = e.target.value; state.page = 1; syncChips(); applyFilters(); };
    $("#f-cat").onchange = (e) => { state.filters.category = e.target.value; state.page = 1; applyFilters(); };
    $("#f-dept").onchange = (e) => { state.filters.department = e.target.value; state.page = 1; applyFilters(); };
    $("#f-ver").onchange = (e) => { state.filters.verified = e.target.value; state.page = 1; applyFilters(); };
    $("#chips").querySelectorAll(".chip").forEach((chip) => {
      chip.onclick = () => {
        state.filters.status = chip.dataset.s;
        $("#f-status").value = chip.dataset.s;
        state.page = 1;
        syncChips();
        applyFilters();
      };
    });

    try {
      const [reports, cats, depts] = await Promise.all([
        api("/admin/reports"),
        api("/categories"),
        api("/departments"),
      ]);
      state.reports = reports;
      state.categories = cats;
      state.departments = depts;
      $("#f-cat").innerHTML =
        `<option value="">All categories</option>` +
        cats.map((x) => `<option value="${x.id}">${esc(x.name)}</option>`).join("");
      $("#f-dept").innerHTML =
        `<option value="">All departments</option>` +
        depts.map((x) => `<option value="${x.id}">${esc(x.name)}</option>`).join("");
      applyFilters();
      updateNavBadge();
    } catch (e) {
      $("#rtable").innerHTML = emptyBlock("Could not load reports", e.message);
    }
  }

  function syncChips() {
    $("#chips")?.querySelectorAll(".chip").forEach((c) =>
      c.classList.toggle("on", c.dataset.s === state.filters.status)
    );
  }

  function applyFilters() {
    const f = state.filters;
    const q = f.q.toLowerCase();
    state.filtered = state.reports.filter((r) => {
      if (f.status && r.status !== f.status) return false;
      if (f.category && String(r.category_id) !== String(f.category)) return false;
      if (f.department && String(r.department_id || "") !== String(f.department)) return false;
      if (f.verified !== "" && String(r.is_verified) !== f.verified) return false;
      if (q) {
        const hay = `${r.report_code} ${r.title} ${r.location_address || ""} ${r.author_name || ""}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    state.filtered.sort((a, b) => (b.created_at || "").localeCompare(a.created_at || ""));
    renderReportTable();
  }

  function renderReportTable() {
    const box = $("#rtable");
    if (!box) return;
    const total = state.filtered.length;
    if (!total) {
      box.innerHTML = emptyBlock("No matching reports", "Try clearing the search or filters.");
      $("#pager").innerHTML = "";
      return;
    }
    const pages = Math.max(1, Math.ceil(total / state.perPage));
    if (state.page > pages) state.page = pages;
    const start = (state.page - 1) * state.perPage;
    const rows = state.filtered.slice(start, start + state.perPage);

    box.innerHTML = `<table><thead><tr>
        <th>Code</th><th>Problem</th><th>Reporter</th><th>Category</th>
        <th>Status</th><th>Verified</th><th>Reported</th><th style="text-align:right">Actions</th>
      </tr></thead><tbody>
      ${rows
        .map(
          (r) => `<tr>
        <td><span class="code">${esc(r.report_code)}</span></td>
        <td class="title-cell" style="cursor:pointer" data-open="${r.id}">${esc(r.title)}
          <div class="sub">${esc(r.location_address || "—")}</div></td>
        <td>${esc(r.author_name || "—")}</td>
        <td><span class="dot" style="background:${esc(r.category_color || "#1565c0")}"></span>${esc(r.category_name)}</td>
        <td>${badge(r.status)}</td>
        <td>${r.is_verified ? '<span class="badge badge-Resolved">✓ verified</span>' : '<span class="muted small">—</span>'}</td>
        <td class="muted" style="white-space:nowrap">${fmtDate(r.created_at)}</td>
        <td style="text-align:right;white-space:nowrap">
          <button class="icon-btn-sm" data-open="${r.id}" title="Open details">👁</button>
          <button class="icon-btn-sm" data-verify="${r.id}" title="Toggle verification">${r.is_verified ? "🚫" : "✅"}</button>
          <button class="icon-btn-sm" data-status="${r.id}" title="Change status">✎</button>
          <button class="icon-btn-sm" data-assign="${r.id}" title="Assign department">🏢</button>
          <button class="icon-btn-sm" data-forward="${r.id}" title="Confirm and send to the category's department">📤</button>
          <button class="icon-btn-sm" data-del="${r.id}" title="Delete" style="background:#fdecec;color:#e5484d">🗑</button>
        </td></tr>`
        )
        .join("")}
      </tbody></table>`;

    box.querySelectorAll("[data-open]").forEach((el) =>
      (el.onclick = () => openReportModal(Number(el.dataset.open)))
    );
    box.querySelectorAll("[data-verify]").forEach((el) =>
      (el.onclick = () => toggleVerify(Number(el.dataset.verify)))
    );
    box.querySelectorAll("[data-status]").forEach((el) =>
      (el.onclick = () => openStatusModal(Number(el.dataset.status)))
    );
    box.querySelectorAll("[data-assign]").forEach((el) =>
      (el.onclick = () => openAssignModal(Number(el.dataset.assign)))
    );
    box.querySelectorAll("[data-forward]").forEach((el) =>
      (el.onclick = () => forwardReport(Number(el.dataset.forward)))
    );
    box.querySelectorAll("[data-del]").forEach((el) =>
      (el.onclick = () => deleteReport(Number(el.dataset.del)))
    );

    $("#pager").innerHTML = `
      <span class="info">${start + 1}–${Math.min(start + state.perPage, total)} of ${total}</span>
      <button class="btn btn-sm" id="prev" ${state.page <= 1 ? "disabled" : ""}>‹ Prev</button>
      <span class="info">Page ${state.page}/${pages}</span>
      <button class="btn btn-sm" id="next" ${state.page >= pages ? "disabled" : ""}>Next ›</button>`;
    $("#prev").onclick = () => { state.page--; renderReportTable(); };
    $("#next").onclick = () => { state.page++; renderReportTable(); };
  }

  async function loadReports() {
    try {
      state.reports = await api("/admin/reports");
      applyFilters();
      updateNavBadge();
      toast("Reports refreshed");
    } catch (e) {
      toast(e.message, true);
    }
  }

  async function updateNavBadge() {
    try {
      const all = state.reports.length ? state.reports : await api("/admin/reports");
      const pending = all.filter((r) => PENDING_STATUSES.includes(r.status)).length;
      const el = $("#nav-report-badge");
      el.textContent = pending;
      el.classList.toggle("hidden", pending === 0);
      if (!state.reports.length) state.reports = all;
    } catch { /* badge is non-critical */ }
  }

  // ------------------------------------------------------ report modal
  async function openReportModal(id) {
    const r = state.reports.find((x) => x.id === id);
    openModal(`<div class="modal-head"><h3>Report details</h3>
      <button class="btn btn-ghost btn-sm" onclick="closeModal()">Close</button></div>
      <div class="modal-body" id="rm-body">${loadingBlock("Loading report…")}</div>
      <div class="modal-foot">
        <button class="btn btn-sm" id="rm-verify">Toggle verification</button>
        <button class="btn btn-sm" id="rm-status">Change status</button>
        <button class="btn btn-sm" id="rm-assign">Assign department</button>
        <button class="btn btn-primary btn-sm" id="rm-forward">Confirm &amp; send 📤</button>
      </div>`);

    try {
      const [hist, confs] = await Promise.all([
        api(`/admin/reports/${id}/history`),
        api(`/reports/${id}/confirmations`).catch(() => []),
      ]);
      const cur = r || (await api(`/admin/reports?q=${encodeURIComponent("")}`)).find((x) => x.id === id);
      const imgs = cur.images || [];
      const photo = imgs[0]?.url;
      // The reporter's proof photo is the most recently uploaded image
      const awaitingReview = cur.status === "Citizen Confirmed";
      const proofUrl = awaitingReview && imgs.length > 1 ? imgs[imgs.length - 1].url : null;
      $("#rm-body").innerHTML = `
        ${photo ? `<img class="detail-photo" src="${esc(photo)}" alt="Report photo"
             onerror="this.style.display='none'"/>` : ""}
        ${awaitingReview && photo && !proofUrl
          ? `<div class="muted small" style="margin-top:5px">📷 Completion proof uploaded by the reporter</div>`
          : ""}
        ${proofUrl ? `<div style="margin-top:14px">
             <img class="detail-photo" src="${esc(proofUrl)}" alt="Completion proof"
                  onerror="this.style.display='none'"/>
             <div class="muted small" style="margin-top:5px">📷 Completion proof uploaded by the reporter - review, then Resolve</div>
           </div>` : ""}
        <div style="display:flex;gap:8px;align-items:center;margin-top:${photo ? "14px" : "0"};flex-wrap:wrap">
          <span class="code">${esc(cur.report_code)}</span>${badge(cur.status)}
          ${cur.is_verified ? '<span class="badge badge-Resolved">✓ verified</span>' : ""}
          ${awaitingReview ? '<span class="badge badge-Citizen-Confirmed">📷 proof to review</span>' : ""}
        </div>
        <h3 style="margin-top:10px">${esc(cur.title)}</h3>
        <p class="muted" style="margin-top:6px;line-height:1.55">${esc(cur.description)}</p>
        <dl class="kv">
          <dt>Category</dt><dd><span class="dot" style="background:${esc(cur.category_color || "#1565c0")}"></span>${esc(cur.category_name)}${deptForReport(cur) ? ` <span class="muted small">→ ${esc(deptForReport(cur))}</span>` : ""}</dd>
          <dt>Reporter</dt><dd>${esc(cur.author_name || "—")}</dd>
          <dt>Location</dt><dd>${esc(cur.location_address || "—")}<br/>
            <span class="muted small">${Number(cur.latitude).toFixed(5)}, ${Number(cur.longitude).toFixed(5)}</span></dd>
          <dt>Department</dt><dd>${esc(cur.department_name || "Not assigned")}</dd>
          <dt>Confirmations</dt><dd>${cur.confirmations_count ?? confs.length}</dd>
          <dt>Reported</dt><dd>${fmtDate(cur.created_at)}</dd>
          ${cur.resolved_at ? `<dt>Resolved</dt><dd>${fmtDate(cur.resolved_at)}</dd>` : ""}
          ${cur.resolution_notes ? `<dt>Resolution</dt><dd>${esc(cur.resolution_notes)}</dd>` : ""}
        </dl>
        <h4 style="margin-top:18px;font-size:13.5px">Status timeline</h4>
        <div class="timeline">
          <div class="tl-item"><div class="tl-dot" style="border-color:#1565c0"></div>
            <div class="tl-text">Report submitted<div class="when">${fmtDate(cur.created_at)}</div></div></div>
          ${hist
            .map(
              (h) => `<div class="tl-item">
            <div class="tl-dot" style="border-color:${STATUS_COLOR[h.new_status] || "#1565c0"}"></div>
            <div class="tl-text"><strong>${esc(h.new_status)}</strong>
              ${h.note ? `<div>${esc(h.note)}</div>` : ""}
              <div class="when">${fmtDate(h.created_at)}</div></div></div>`
            )
            .join("")}
          ${hist.length === 0 ? `<div class="muted small">No status changes yet.</div>` : ""}
        </div>`;
      $("#rm-verify").onclick = () => { closeModal(); toggleVerify(id); };
      $("#rm-status").onclick = () => { closeModal(); openStatusModal(id); };
      $("#rm-assign").onclick = () => { closeModal(); openAssignModal(id); };
      $("#rm-forward").onclick = () => { closeModal(); forwardReport(id); };
    } catch (e) {
      $("#rm-body").innerHTML = emptyBlock("Could not load report", e.message);
    }
  }

  function openStatusModal(id) {
    const r = state.reports.find((x) => x.id === id);
    openModal(`<div class="modal-head"><h3>Change status · ${esc(r?.report_code || id)}</h3>
      <button class="btn btn-ghost btn-sm" onclick="closeModal()">Close</button></div>
      <div class="modal-body">
        <div class="field"><label>New status</label>
          <select id="st-val">${STATUSES.map(
            (s) => `<option ${r?.status === s ? "selected" : ""}>${s}</option>`
          ).join("")}</select></div>
        <div class="field"><label>Note to the citizen (optional)</label>
          <textarea id="st-note" rows="3" placeholder="e.g. Team dispatched, repair scheduled for tomorrow"></textarea></div>
        <div class="field"><label>Resolution notes (for Resolved)</label>
          <textarea id="st-res" rows="2" placeholder="e.g. Leak sealed, supply restored"></textarea></div>
      </div>
      <div class="modal-foot">
        <button class="btn btn-ghost" onclick="closeModal()">Cancel</button>
        <button class="btn btn-primary" id="st-save">Save status</button>
      </div>`);

    $("#st-save").onclick = async () => {
      const btn = $("#st-save");
      btn.disabled = true;
      btn.textContent = "Saving…";
      try {
        await api(`/admin/reports/${id}/status`, {
          method: "PATCH",
          body: JSON.stringify({
            status: $("#st-val").value,
            note: $("#st-note").value.trim() || null,
            resolution_notes: $("#st-res").value.trim() || null,
          }),
        });
        closeModal();
        toast("Status updated");
        afterMutation();
      } catch (e) {
        btn.disabled = false;
        btn.textContent = "Save status";
        toast(e.message, true);
      }
    };
  }

  function openAssignModal(id) {
    const r = state.reports.find((x) => x.id === id);
    if (!state.departments.length) {
      toast("Loading departments…", false);
      api("/departments")
        .then((d) => { state.departments = d; openAssignModal(id); })
        .catch((e) => toast(e.message, true));
      return;
    }
    openModal(`<div class="modal-head"><h3>Assign department · ${esc(r?.report_code || id)}</h3>
      <button class="btn btn-ghost btn-sm" onclick="closeModal()">Close</button></div>
      <div class="modal-body">
        <div class="field"><label>Department</label>
          <select id="as-val">${state.departments.map(
            (d) => `<option value="${d.id}" ${r?.department_id === d.id ? "selected" : ""}>${esc(d.name)}</option>`
          ).join("")}</select></div>
        <p class="muted small">The citizen gets a notification that their report was routed to this department.</p>
      </div>
      <div class="modal-foot">
        <button class="btn btn-ghost" onclick="closeModal()">Cancel</button>
        <button class="btn btn-primary" id="as-save">Assign</button>
      </div>`);

    $("#as-save").onclick = async () => {
      const btn = $("#as-save");
      btn.disabled = true;
      btn.textContent = "Assigning…";
      try {
        await api(`/admin/reports/${id}/assign`, {
          method: "PATCH",
          body: JSON.stringify({ department_id: Number($("#as-val").value) }),
        });
        closeModal();
        toast("Department assigned");
        afterMutation();
      } catch (e) {
        btn.disabled = false;
        btn.textContent = "Assign";
        toast(e.message, true);
      }
    };
  }

  async function toggleVerify(id) {
    const r = state.reports.find((x) => x.id === id);
    try {
      await api(`/admin/reports/${id}/verify`, {
        method: "PATCH",
        body: JSON.stringify({ is_verified: !r?.is_verified }),
      });
      toast(r?.is_verified ? "Verification removed" : "Report verified");
      afterMutation();
    } catch (e) {
      toast(e.message, true);
    }
  }

  // One click: verify the report and send it to the department that handles
  // its category (e.g. Blocked drainage -> Sewerage & Drainage Dept.).
  function deptForReport(r) {
    const cat = (state.categories || []).find((c) => c.id === r?.category_id);
    return cat?.department_name || null;
  }

  async function forwardReport(id) {
    const r = state.reports.find((x) => x.id === id);
    const target = deptForReport(r);
    const ok = confirm(
      `Confirm and send ${r?.report_code || ""} to ${
        target || "its department"
      }?\n\nThis marks the report verified and moves it to In Progress.`
    );
    if (!ok) return;
    try {
      const updated = await api(`/admin/reports/${id}/forward`, {
        method: "PATCH",
      });
      toast(`Confirmed & sent to ${updated.department_name || "department"}`);
      afterMutation();
    } catch (e) {
      toast(e.message, true);
    }
  }

  async function deleteReport(id) {
    const r = state.reports.find((x) => x.id === id);
    const ok = confirm(`Delete ${r?.report_code || "this report"} permanently?\n\nThis removes the report, its photos and its history. This cannot be undone.`);
    if (!ok) return;
    try {
      await api(`/admin/reports/${id}`, { method: "DELETE" });
      toast("Report deleted");
      afterMutation();
    } catch (e) {
      toast(e.message, true);
    }
  }

  async function afterMutation() {
    try {
      state.reports = await api("/admin/reports");
      if (state.view === "reports") applyFilters();
      else if (state.view === "overview") renderOverview();
      updateNavBadge();
    } catch { /* ignore refresh failure */ }
  }

  // ------------------------------------------------------------- users
  async function renderUsers() {
    const c = $("#content");
    c.innerHTML = `
      <div class="card">
        <div class="card-head">
          <div class="filters" style="flex:1">
            <input id="uq" placeholder="Search name, email or mobile…" />
          </div>
          <button class="btn btn-sm" id="ureload">⟳ Refresh</button>
        </div>
        <div class="table-wrap" id="utable">${loadingBlock("Loading citizens…")}</div>
      </div>`;
    $("#ureload").onclick = () => loadUsers("");
    $("#uq").oninput = debounce(() => loadUsers($("#uq").value.trim()), 250);
    loadUsers("");
  }

  async function loadUsers(q) {
    const box = $("#utable");
    try {
      const users = await api(`/admin/users${q ? `?q=${encodeURIComponent(q)}` : ""}`);
      if (!users.length) { box.innerHTML = emptyBlock("No citizens found", "Try a different search."); return; }
      box.innerHTML = `<table><thead><tr>
        <th>Citizen</th><th>Contact</th><th>Role</th><th>Reports</th><th>Joined</th><th>Status</th><th style="text-align:right">Action</th>
      </tr></thead><tbody>${users
        .map(
          (u) => `<tr>
        <td><div style="display:flex;gap:10px;align-items:center">
          <div style="width:34px;height:34px;border-radius:50%;background:#e3f0fd;color:#1565c0;
            display:flex;align-items:center;justify-content:center;font-weight:800;font-size:13px">${esc(initials(u.full_name))}</div>
          <div><strong>${esc(u.full_name)}</strong><div class="muted small">${esc(u.email)}</div></div></div></td>
        <td class="muted">${esc(u.mobile || "—")}</td>
        <td>${u.role === "admin" ? '<span class="badge badge-In-Progress">admin</span>' : '<span class="badge badge-Submitted">citizen</span>'}</td>
        <td><strong>${u.report_count}</strong></td>
        <td class="muted">${fmtDate(u.created_at)}</td>
        <td>${u.is_active ? '<span class="badge badge-Resolved">active</span>' : '<span class="badge badge-Rejected">disabled</span>'}</td>
        <td style="text-align:right">
          <button class="btn btn-sm ${u.is_active ? "btn-danger" : ""}" data-toggle="${u.id}">
            ${u.is_active ? "Disable" : "Enable"}</button></td></tr>`
        )
        .join("")}</tbody></table>`;
      box.querySelectorAll("[data-toggle]").forEach((btn) =>
        (btn.onclick = async () => {
          btn.disabled = true;
          try {
            await api(`/admin/users/${btn.dataset.toggle}/toggle`, { method: "PATCH" });
            toast("User status updated");
            loadUsers(q);
          } catch (e) {
            btn.disabled = false;
            toast(e.message, true);
          }
        })
      );
    } catch (e) {
      box.innerHTML = emptyBlock("Could not load citizens", e.message);
    }
  }

  // ------------------------------------------------------- departments
  async function renderDepartments() {
    const c = $("#content");
    c.innerHTML = `
      <div class="card">
        <div class="card-head"><h2>Responsible departments</h2><span style="flex:1"></span>
          <button class="btn btn-primary btn-sm" id="add-dept">＋ Add department</button></div>
        <div class="table-wrap" id="dtable">${loadingBlock("Loading departments…")}</div>
      </div>`;
    $("#add-dept").onclick = openDeptModal;
    try {
      const [depts, reports] = await Promise.all([api("/departments"), api("/admin/reports")]);
      state.departments = depts;
      if (!depts.length) {
        $("#dtable").innerHTML = emptyBlock("No departments", "Add one to start assigning reports.");
        return;
      }
      $("#dtable").innerHTML = `<table><thead><tr>
        <th>Department</th><th>Contact</th><th>Reports assigned</th><th>Active now</th><th>Resolved</th><th style="text-align:right">Action</th>
      </tr></thead><tbody>${depts
        .map((d) => {
          const mine = reports.filter((r) => r.department_id === d.id);
          const active = mine.filter((r) => !["Resolved", "Rejected"].includes(r.status)).length;
          const done = mine.filter((r) => r.status === "Resolved").length;
          return `<tr>
          <td><strong>${esc(d.name)}</strong>${d.description ? `<div class="muted small">${esc(d.description)}</div>` : ""}</td>
          <td class="muted">${esc(d.email || "—")}${d.phone ? `<div class="muted small">${esc(d.phone)}</div>` : ""}</td>
          <td><strong>${mine.length}</strong></td>
          <td>${active ? `<span class="badge badge-In-Progress">${active} open</span>` : '<span class="muted">—</span>'}</td>
          <td>${done ? `<span class="badge badge-Resolved">${done} done</span>` : '<span class="muted">—</span>'}</td>
          <td style="text-align:right">
            <button class="btn btn-sm" data-edit="${d.id}">Edit</button>
            <button class="btn btn-sm btn-danger" data-rm="${d.id}">Remove</button></td></tr>`;
        })
        .join("")}</tbody></table>`;
      $("#dtable").querySelectorAll("[data-edit]").forEach((b) =>
        (b.onclick = () => openDeptModal(depts.find((d) => d.id === Number(b.dataset.edit))))
      );
      $("#dtable").querySelectorAll("[data-rm]").forEach((b) =>
        (b.onclick = async () => {
          if (!confirm("Remove this department? Reports already assigned keep their history.")) return;
          try {
            await api(`/admin/departments/${b.dataset.rm}`, { method: "DELETE" });
            toast("Department removed");
            renderDepartments();
          } catch (e) { toast(e.message, true); }
        })
      );
    } catch (e) {
      $("#dtable").innerHTML = emptyBlock("Could not load departments", e.message);
    }
  }

  function openDeptModal(dept) {
    openModal(`<div class="modal-head"><h3>${dept ? "Edit" : "Add"} department</h3>
      <button class="btn btn-ghost btn-sm" onclick="closeModal()">Close</button></div>
      <div class="modal-body">
        <div class="field"><label>Name *</label><input id="d-name" value="${esc(dept?.name || "")}" placeholder="e.g. Water Board Maintenance"/></div>
        <div class="field"><label>Description</label><textarea id="d-desc" rows="2" placeholder="What this team handles">${esc(dept?.description || "")}</textarea></div>
        <div class="field"><label>Email</label><input id="d-email" type="email" value="${esc(dept?.email || "")}" placeholder="dept@city.gov"/></div>
        <div class="field"><label>Phone</label><input id="d-phone" value="${esc(dept?.phone || "")}" placeholder="+91 …"/></div>
      </div>
      <div class="modal-foot">
        <button class="btn btn-ghost" onclick="closeModal()">Cancel</button>
        <button class="btn btn-primary" id="d-save">${dept ? "Save" : "Create"}</button>
      </div>`);

    $("#d-save").onclick = async () => {
      const name = $("#d-name").value.trim();
      if (name.length < 2) { toast("Name is required (min 2 chars)", true); return; }
      const payload = {
        name,
        description: $("#d-desc").value.trim() || null,
        email: $("#d-email").value.trim() || null,
        phone: $("#d-phone").value.trim() || null,
      };
      const btn = $("#d-save");
      btn.disabled = true;
      try {
        if (dept) await api(`/admin/departments/${dept.id}`, { method: "PUT", body: JSON.stringify(payload) });
        else await api("/admin/departments", { method: "POST", body: JSON.stringify(payload) });
        closeModal();
        toast(dept ? "Department updated" : "Department created");
        renderDepartments();
      } catch (e) {
        btn.disabled = false;
        toast(e.message, true);
      }
    };
  }

  // ------------------------------------------------------------- modal
  function openModal(html) {
    $("#modal").innerHTML = html;
    $("#modal-backdrop").classList.remove("hidden");
  }
  window.closeModal = () => $("#modal-backdrop").classList.add("hidden");
  $("#modal-backdrop").addEventListener("click", (e) => {
    if (e.target.id === "modal-backdrop") window.closeModal();
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") window.closeModal();
  });

  // -------------------------------------------------------------- misc
  function debounce(fn, ms) {
    let t;
    return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
  }

  $("#login-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const btn = $("#login-btn");
    const errBox = $("#login-error");
    errBox.classList.add("hidden");
    btn.disabled = true;
    btn.textContent = "Logging in…";
    try {
      await login($("#login-email").value.trim(), $("#login-password").value);
      toast("Welcome back, administrator");
    } catch (err) {
      errBox.textContent = err.message;
      errBox.classList.remove("hidden");
    } finally {
      btn.disabled = false;
      btn.textContent = "Log in";
    }
  });

  $("#logout-btn").addEventListener("click", () => logout(true));
  $("#menu-toggle").addEventListener("click", () => $("#sidebar").classList.toggle("open"));
  window.addEventListener("hashchange", route);

  // -------------------------------------------------------------- boot
  (async () => {
    if (state.token) {
      try {
        await loadAdmin();
        showApp();
        return;
      } catch {
        sessionStorage.removeItem("ww_token");
        state.token = null;
      }
    }
    $("#login-view").classList.remove("hidden");
  })();
})();
