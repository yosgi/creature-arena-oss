(() => {
  const current = ARENA_RELEASE;
  const updateParam = "arena_update";
  const dismissedKey = "creature-arena:dismissed-web-update";
  const text = {
    zh: {
      version: "当前版本", unknown: "未标记", latest: "已确认是最新版",
      available: "有新版本", updated: "已更新到最新版", details: "版本信息",
      target: "目标版本", running: "正在运行", later: "稍后", close: "关闭",
      install: "清缓存并更新", retry: "检查更新", installing: "正在清理游戏缓存并重新加载…",
      failed: "这次刷新没有载入最新版，可以再试一次。",
      offline: "暂时无法确认最新版，当前版本仍可继续游玩。",
      notes: "本次更新", missing: "这个版本没有附上更新说明。",
      check: "正在检查版本…",
      explore: "自由探索 · 开放世界 →",
    },
    en: {
      version: "Version", unknown: "Unlabeled", latest: "You’re on the latest version",
      available: "Update available", updated: "Updated to the latest version", details: "Version info",
      target: "New version", running: "Running version", later: "Later", close: "Close",
      install: "Clear cache & update", retry: "Check again", installing: "Clearing game cache and reloading…",
      failed: "The latest build didn’t load. You can try updating again.",
      offline: "Couldn’t verify the latest version. You can keep playing this build.",
      notes: "What changed", missing: "No release notes were provided for this build.",
      check: "Checking for updates…",
      explore: "Open-world adventure →",
    },
  };

  document.body.insertAdjacentHTML("beforeend", `
    <button id="arena-version" type="button" hidden></button>
    <a id="arena-explore" href="/prologue/" hidden></a>
    <dialog id="arena-update" aria-labelledby="arena-update-title" aria-describedby="arena-update-status">
      <div class="arena-update-content">
        <h2 id="arena-update-title"></h2>
        <div id="arena-builds"></div>
        <p id="arena-update-status" role="status" hidden></p>
        <section id="arena-notes">
          <h3></h3>
          <ul></ul>
          <p></p>
        </section>
        <div class="arena-update-actions">
          <button type="button" id="arena-later" autofocus></button>
          <button type="button" id="arena-install"></button>
        </div>
      </div>
    </dialog>`);
  const badge = document.querySelector("#arena-version");
  // 主菜单右下角的入口：进开放世界（/prologue/）。和版本按钮一样只在主菜单显示，进了对战就藏起来。
  const explore = document.querySelector("#arena-explore");
  const dialog = document.querySelector("#arena-update");
  const title = dialog.querySelector("h2");
  const builds = dialog.querySelector("#arena-builds");
  const status = dialog.querySelector("#arena-update-status");
  const notes = dialog.querySelector("#arena-notes");
  const later = dialog.querySelector("#arena-later");
  const install = dialog.querySelector("#arena-install");

  let locale = "en";
  let menu = false;
  let latest = null;
  let pending = null;
  let installing = false;
  const validBuild = id => typeof id === "string" && /^[0-9a-f]{40}$/.test(id);
  const short = id => validBuild(id) ? id.slice(0, 8) : text[locale].unknown;
  const firstUrl = new URL(location.href);
  let requested = firstUrl.searchParams.get(updateParam);
  let dismissed = "";
  let updated = false;
  if (!validBuild(requested)) requested = null;
  try { dismissed = sessionStorage.getItem(dismissedKey) || ""; } catch {}

  function clearRequest() {
    requested = null;
    const url = new URL(location.href);
    url.searchParams.delete(updateParam);
    history.replaceState(history.state, "", url);
  }

  function render() {
    const words = text[locale];
    const available = latest && latest.source_commit !== current.source_commit;
    badge.hidden = !menu;
    explore.hidden = !menu;
    explore.textContent = text[locale].explore;
    badge.textContent = words.version + " " + short(current.source_commit) + (available ? " · " + words.available : "");
    title.textContent = updated ? words.updated : available ? words.available : latest ? words.latest : words.details;
    builds.textContent = words.running + " " + short(current.source_commit) +
      (available ? "  →  " + words.target + " " + short(latest.source_commit) : "");
    status.textContent = installing ? words.installing : pending ? words.check :
      available && requested ? words.failed : latest ? "" : words.offline;
    status.hidden = !status.textContent;
    const release = available ? latest : current;
    const entries = release.notes?.[locale] || [];
    notes.querySelector("h3").textContent = words.notes;
    notes.querySelector("ul").replaceChildren(...entries.map(entry => {
      const li = document.createElement("li");
      li.textContent = entry;
      return li;
    }));
    notes.querySelector("p").textContent = entries.length ? "" : words.missing;
    notes.querySelector("p").hidden = entries.length > 0;
    later.textContent = available ? words.later : words.close;
    later.disabled = installing;
    install.textContent = available ? words.install : words.retry;
    install.hidden = !!latest && !available;
    install.disabled = installing || !!pending;
  }

  function present() {
    render();
    if (menu && !dialog.open) dialog.showModal();
  }

  function offer() {
    if (menu && (updated || (latest && latest.source_commit !== current.source_commit && latest.source_commit !== dismissed))) {
      present();
    } else {
      render();
    }
  }

  function check() {
    if (pending || installing || !validBuild(current.source_commit)) return;
    const abort = new AbortController();
    const timeout = setTimeout(() => abort.abort(), 8000);
    pending = fetch(new URL("version.json", document.baseURI), { cache: "no-store", signal: abort.signal })
      .then(response => {
        if (!response.ok) throw new Error("Version unavailable");
        return response.json();
      })
      .then(release => {
        if (!validBuild(release.source_commit)) throw new Error("Invalid version");
        const notes = Object.fromEntries(Object.keys(text).map(lang => [
          lang, Array.isArray(release.notes?.[lang]) ? release.notes[lang].filter(item => typeof item === "string") : [],
        ]));
        latest = { source_commit: release.source_commit, notes };
        if (latest.source_commit === current.source_commit && requested) {
          updated = true;
          clearRequest();
        }
      })
      .catch(() => { latest = null; })
      .finally(() => {
        clearTimeout(timeout);
        pending = null;
        offer();
      });
    render();
  }

  function dismiss() {
    updated = false;
    if (latest && latest.source_commit !== current.source_commit) {
      dismissed = latest.source_commit;
      try { sessionStorage.setItem(dismissedKey, dismissed); } catch {}
    }
    if (requested) clearRequest();
    dialog.close();
    badge.focus();
  }

  badge.addEventListener("click", () => {
    present();
    check();
  });
  later.addEventListener("click", dismiss);
  dialog.addEventListener("cancel", event => {
    event.preventDefault();
    if (!installing) dismiss();
  });
  install.addEventListener("click", async () => {
    if (!latest) {
      check();
      return;
    }
    if (!menu || installing || latest.source_commit === current.source_commit) return;
    installing = true;
    render();
    try {
      const keys = await window.caches.keys();
      await Promise.allSettled(keys.filter(key => key.startsWith("creature-arena:") || key.startsWith("creature-arena-"))
        .map(key => window.caches.delete(key)));
    } catch {}
    const url = new URL(location.href);
    url.searchParams.set(updateParam, latest.source_commit);
    location.replace(url);
  });

  window.__creatureArenaUpdates = {
    setMenu(isMenu, language) {
      menu = isMenu;
      locale = language === "zh_CN" ? "zh" : "en";
      if (!menu && dialog.open) dialog.close();
      offer();
    },
  };

  document.addEventListener("visibilitychange", () => { if (!document.hidden) check(); });
  window.addEventListener("pageshow", check);
  setInterval(() => { if (!document.hidden) check(); }, 60000);
  check();
})();
