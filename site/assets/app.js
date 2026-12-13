(function () {
  "use strict";

  const cfg = window.VIVA_SITE_CONFIG || {};
  const originBase =
    cfg.customDomainOverride && cfg.customDomainOverride.trim() !== ""
      ? cfg.customDomainOverride.replace(/\/+$/, "")
      : window.location && window.location.protocol && window.location.protocol.startsWith("http")
      ? window.location.origin
      : (cfg.defaultSiteBaseUrl || "https://vivasystemtools.pages.dev").replace(/\/+$/, "");

  const launcherUrl = originBase + (cfg.launcherPath || "/get.ps1");
  const manifestUrl = originBase + (cfg.manifestPath || "/releases/manifest.json");
  const zipUrl = originBase + "/releases/" + (cfg.zipFileName || "VivaSystemTools-v1.0.0.zip");
  const sumsUrl = originBase + (cfg.checksumsPath || "/releases/SHA256SUMS.txt");

  const quickLaunchCmd = `irm "${launcherUrl}" | iex`;
  const downloadInspectCmd =
    `$vivaGet = "$env:TEMP\\viva-get.ps1"; ` +
    `Invoke-WebRequest "${launcherUrl}" -OutFile $vivaGet -UseBasicParsing; ` +
    `Get-Content $vivaGet`;
  const launchCmd =
    `powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\\viva-get.ps1" -BaseUrl "${originBase}"`;
  const verifyOnlyCmd =
    `powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\\viva-get.ps1" -BaseUrl "${originBase}" -VerifyOnly`;

  // Hydrate dynamic URLs and commands across the page
  document.querySelectorAll("[data-viva-cmd='quickLaunch']").forEach((el) => {
    el.textContent = quickLaunchCmd;
  });

  document.querySelectorAll("[data-viva-cmd='downloadInspect']").forEach((el) => {
    el.textContent = downloadInspectCmd;
  });

  document.querySelectorAll("[data-viva-cmd='launch']").forEach((el) => {
    el.textContent = launchCmd;
  });

  document.querySelectorAll("[data-viva-cmd='verifyOnly']").forEach((el) => {
    el.textContent = verifyOnlyCmd;
  });

  document.querySelectorAll("[data-viva-href='github']").forEach((el) => {
    el.setAttribute("href", cfg.githubRepoUrl || "#");
  });

  document.querySelectorAll("[data-viva-href='zip']").forEach((el) => {
    el.setAttribute("href", zipUrl);
  });

  document.querySelectorAll("[data-viva-href='launcher']").forEach((el) => {
    el.setAttribute("href", launcherUrl);
  });

  document.querySelectorAll("[data-viva-href='sums']").forEach((el) => {
    el.setAttribute("href", sumsUrl);
  });

  document.querySelectorAll("[data-viva-href='manifest']").forEach((el) => {
    el.setAttribute("href", manifestUrl);
  });

  document.querySelectorAll("[data-viva-text='version']").forEach((el) => {
    el.textContent = "v" + (cfg.version || "1.0.0");
  });

  document.querySelectorAll("[data-viva-text='baseUrl']").forEach((el) => {
    el.textContent = originBase;
  });

  // Copy button wiring
  document.querySelectorAll("[data-copy-target]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const targetId = btn.getAttribute("data-copy-target");
      const targetEl = document.getElementById(targetId);
      if (!targetEl) return;

      const text = targetEl.textContent.trim();
      try {
        await navigator.clipboard.writeText(text);
        const orig = btn.textContent;
        btn.textContent = "Copied!";
        setTimeout(() => {
          btn.textContent = orig;
        }, 1600);
      } catch (_err) {
        btn.textContent = "Select & Copy";
      }
    });
  });

  // Tab switching
  document.querySelectorAll(".tab-btn").forEach((tab) => {
    tab.addEventListener("click", () => {
      const group = tab.getAttribute("data-tab-group");
      const target = tab.getAttribute("data-tab-target");

      document
        .querySelectorAll(`.tab-btn[data-tab-group="${group}"]`)
        .forEach((b) => b.classList.remove("active"));
      document
        .querySelectorAll(`.tab-panel[data-tab-group="${group}"]`)
        .forEach((p) => p.classList.remove("active"));

      tab.classList.add("active");
      const panel = document.getElementById(target);
      if (panel) panel.classList.add("active");
    });
  });

  // Mobile nav toggle
  const navToggle = document.getElementById("navToggle");
  const navLinks = document.getElementById("navLinks");
  if (navToggle && navLinks) {
    navToggle.addEventListener("click", () => {
      navLinks.classList.toggle("open");
    });
  }

  // Load live manifest metadata if served over HTTP(S)
  if (window.location && window.location.protocol && window.location.protocol.startsWith("http")) {
    fetch(cfg.manifestPath || "/releases/manifest.json")
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (!data) return;
        const shaEl = document.getElementById("manifestSha256");
        const dateEl = document.getElementById("manifestDate");
        if (shaEl && data.sha256) shaEl.textContent = data.sha256;
        if (dateEl && data.releaseDate) dateEl.textContent = data.releaseDate;
      })
      .catch(() => {
        // Ignore offline/file:// preview fetch failures gracefully
      });
  }
})();
