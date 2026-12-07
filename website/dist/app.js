"use strict";

const graphics = {
  ega: { name: "EGA", description: "The original PC artwork and palette, preserved for the familiar look you remember.", alt: "EGA graphics: the original pixel-art Colonel in his office and original briefing lettering." },
  genesis: { name: "Genesis", description: "Original-resolution Genesis artwork where available, while the PC version remains the gameplay source.", alt: "Genesis graphics: the donor Colonel portrait and office artwork, displaying the same original PC briefing." },
  upscaled: { name: "Genesis Upscaled", description: "The remastered artwork in high resolution, with carefully rebuilt lettering. Genesis Upscaled was called Upscaled in alpha\u00a04, where it was the default; the Web edition and Alpha\u00a010 downloads now open in Tactical.", alt: "Genesis Upscaled graphics: the Colonel in his office, with restored portrait, desk and briefing lettering." }
};

const comparisonImage = document.querySelector("#comparison-image");
const comparisonStatus = document.querySelector("#comparison-status");
const comparisonPanel = document.querySelector("#comparison-panel");
let comparisonSequence = 0;
let currentMode = "upscaled";

const reducedMotion = () => typeof matchMedia === "function" && matchMedia("(prefers-reduced-motion: reduce)").matches;

function animateSwap(node) {
  if (!node || reducedMotion() || typeof node.animate !== "function") return;
  try {
    node.animate([{ opacity: 0.45 }, { opacity: 1 }], {
      duration: 220,
      easing: "cubic-bezier(0.16, 1, 0.3, 1)"
    });
  } catch {}
}

async function loadImage(src) {
  const image = new Image();
  image.src = src;
  await image.decode();
  return image;
}

document.querySelectorAll('input[name="graphics"]').forEach(input => {
  input.addEventListener("change", async () => {
    const mode = input.value;
    const sequence = ++comparisonSequence;
    comparisonPanel.setAttribute("aria-busy", "true");
    comparisonStatus.removeAttribute("data-tone");
    comparisonStatus.textContent = `Loading ${graphics[mode].name}…`;
    try {
      const src = `assets/images/colonel-${mode}.webp`;
      await loadImage(src);
      if (sequence !== comparisonSequence) return;
      comparisonImage.src = src;
      comparisonImage.alt = graphics[mode].alt;
      animateSwap(comparisonImage);
      document.querySelector("#comparison-caption").textContent = graphics[mode].name;
      document.querySelector("#mode-description").textContent = graphics[mode].description;
      currentMode = mode;
      comparisonStatus.textContent = `${graphics[mode].name} graphics selected.`;
    } catch {
      if (sequence !== comparisonSequence) return;
      document.querySelector(`#mode-${currentMode}`).checked = true;
      comparisonStatus.setAttribute("data-tone", "error");
      comparisonStatus.textContent = "That screenshot could not load. Please try selecting it again.";
    } finally {
      if (sequence === comparisonSequence) comparisonPanel.setAttribute("aria-busy", "false");
    }
  });
});

let mapImage = document.querySelector("#scenario-image");
const mapPanel = document.querySelector("#map-panel");
const mapStatus = document.querySelector("#map-status");
const mapFull = document.querySelector("#map-full");
const mapLinks = [...document.querySelectorAll("[data-scenario]")];
const mapImages = new Map();
const initialMapSource = mapImage.src;
let mapSequence = 0;

function showMapImage(image, alt, animate = false) {
  image.id = mapImage.id;
  image.width = mapImage.width;
  image.height = mapImage.height;
  image.alt = alt;
  if (image !== mapImage) {
    mapImage.replaceWith(image);
    mapImage = image;
    if (animate) animateSwap(image);
  }
}

function loadMap(src) {
  if (mapImages.has(src)) return mapImages.get(src);
  const image = new Image();
  image.decoding = "async";
  image.fetchPriority = "low";
  image.src = src;
  const ready = image.decode().then(() => image).catch(error => {
    mapImages.delete(src);
    throw error;
  });
  mapImages.set(src, ready);
  return ready;
}

// Warm the missions at low priority once the section approaches, the initial map
// first. Keep the decoded image nodes so selecting a map never relies on another
// cache lookup. With Save-Data on, maps load only when a mission is selected.
const saveData = typeof navigator !== "undefined" && navigator.connection?.saveData === true;
let mapsWarmed = false;
let observer;
let picker;
function warmMaps() {
  if (mapsWarmed) return;
  mapsWarmed = true;
  observer?.disconnect();
  picker?.removeEventListener?.("pointerenter", warmMaps);
  picker?.removeEventListener?.("focusin", warmMaps);
  const initial = mapLinks.filter(link => link.href === initialMapSource);
  [...initial, ...mapLinks.filter(link => link.href !== initialMapSource)].forEach(link => {
    loadMap(link.href).then(image => {
      if (mapSequence === 0 && link.href === initialMapSource) showMapImage(image, mapImage.alt);
    }).catch(() => {});
  });
}
const scenarioSection = document.querySelector("#scenarios");
if (!saveData) {
  if (typeof IntersectionObserver !== "function" || !scenarioSection) warmMaps();
  else {
    observer = new IntersectionObserver(entries => {
      if (!entries.some(entry => entry.isIntersecting)) return;
      observer.disconnect();
      warmMaps();
    }, { rootMargin: "1500px 0px" });
    observer.observe(scenarioSection);
    picker = document.querySelector(".scenario-picker");
    picker?.addEventListener("pointerenter", warmMaps, { once: true });
    picker?.addEventListener("focusin", warmMaps, { once: true });
  }
}

// Each picker link carries its mission's slug and name, so map switching needs no
// second copy of the scenario content and no network request beyond the map itself.
const scenarioOf = link => ({ slug: link.dataset.scenario, name: link.textContent.trim() });

async function enableMaps() {
  async function select(link, scenario, reveal) {
    const sequence = ++mapSequence;
    mapStatus.removeAttribute("data-tone");
    mapStatus.textContent = `Loading ${scenario.name}…`;
    mapPanel.setAttribute("aria-busy", "true");
    try {
      const image = await loadMap(link.href);
      if (sequence !== mapSequence) return;
      showMapImage(image, `Restored manual map of ${scenario.name}, showing its roads, terrain, river crossings and marked positions.`, true);
      mapFull.href = link.href;
      mapFull.setAttribute("aria-label", `Open full-size restored map of ${scenario.name}`);
      document.querySelectorAll("[data-brief]").forEach(brief => {
        brief.hidden = brief.dataset.brief !== scenario.slug;
      });
      document.querySelector("#map-open-link").href = link.href;
      document.querySelector("#map-caption").textContent = scenario.name;
      mapLinks.forEach(item => item.removeAttribute("aria-current"));
      link.setAttribute("aria-current", "true");
      mapStatus.textContent = `${scenario.name} map selected.`;
      if (typeof history !== "undefined") {
        try { history.replaceState(null, "", `#scenario-${scenario.slug}`); } catch {}
      }
      if (reveal && typeof matchMedia === "function" && matchMedia("(max-width: 800px)").matches)
        mapPanel.scrollIntoView?.({ block: "nearest", behavior: reducedMotion() ? "auto" : "smooth" });
    } catch {
      if (sequence !== mapSequence) return;
      mapStatus.setAttribute("data-tone", "error");
      mapStatus.textContent = "That map could not load. Please try again, or open its link in a new tab.";
    } finally {
      if (sequence === mapSequence) mapPanel.setAttribute("aria-busy", "false");
    }
  }
  mapLinks.forEach((link, index) => {
    link.addEventListener("click", async event => {
      if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      await select(link, scenarioOf(link), true);
    });
    link.addEventListener("keydown", async event => {
      let nextIndex = -1;
      if (event.key === "ArrowDown" || event.key === "ArrowRight") nextIndex = (index + 1) % mapLinks.length;
      else if (event.key === "ArrowUp" || event.key === "ArrowLeft") nextIndex = (index - 1 + mapLinks.length) % mapLinks.length;
      else if (event.key === "Home") nextIndex = 0;
      else if (event.key === "End") nextIndex = mapLinks.length - 1;
      if (nextIndex === -1) return;
      event.preventDefault?.();
      const target = mapLinks[nextIndex];
      target.focus?.();
      await select(target, scenarioOf(target), false);
    });
  });
  // A shared #scenario-<slug> link opens that mission's map.
  const requested = typeof location !== "undefined" && location.hash.startsWith("#scenario-") ? location.hash.slice(10) : "";
  const sharedLink = requested && mapLinks.find(link => link.dataset.scenario === requested);
  if (sharedLink) {
    scenarioSection?.scrollIntoView?.();
    await select(sharedLink, scenarioOf(sharedLink), false);
  }
}
enableMaps();

const trailer = document.querySelector("#trailer-player");
const trailerCaption = document.querySelector("#trailer-caption");
const initialTrailerHTML = trailerCaption && "innerHTML" in trailerCaption ? trailerCaption.innerHTML : undefined;
const initialTrailerText = trailerCaption ? trailerCaption.textContent : undefined;
let trailerErrored = false;
const showTrailerError = () => {
  trailerErrored = true;
  if (trailerCaption) trailerCaption.textContent = "The trailer could not load. Reload the page or try another browser.";
};
const clearTrailerError = () => {
  if (!trailerErrored || !trailerCaption) return;
  trailerErrored = false;
  if (initialTrailerHTML !== undefined) trailerCaption.innerHTML = initialTrailerHTML;
  else trailerCaption.textContent = initialTrailerText;
};
trailer.addEventListener("error", showTrailerError);
trailer.addEventListener("loadedmetadata", clearTrailerError);
trailer.addEventListener("canplay", clearTrailerError);
trailer.querySelector?.("source:last-of-type")?.addEventListener("error", showTrailerError);
if (trailer.error || trailer.networkState === 3) showTrailerError();

// S5: downloads have equal weight without JavaScript; promote the visitor's own
// desktop platform when it can be detected. Phones and tablets promote nothing.
// The macOS build is Apple Silicon only and the Linux build x86_64 only, so those
// are promoted only on a known matching architecture. Intel and Apple Silicon Macs
// both report "MacIntel"; only Chromium's client hints tell them apart.
async function desktopPlatform() {
  if (typeof navigator === "undefined") return "";
  const agent = navigator.userAgent || "";
  if (/Android|iPhone|iPad|iPod|CrOS/.test(agent) || (/Mac/.test(navigator.platform || "") && navigator.maxTouchPoints > 1)) return "";
  const name = (navigator.userAgentData?.platform || navigator.platform || agent).toLowerCase();
  const win = name.includes("win");
  const mac = name.includes("mac");
  if (!win && !mac && !name.includes("linux")) return "";
  const reported = `${navigator.platform || ""} ${agent}`.toLowerCase();
  let hints = {};
  if (typeof navigator.userAgentData?.getHighEntropyValues === "function") {
    try {
      hints = await navigator.userAgentData.getHighEntropyValues(["architecture", "bitness"]) || {};
    } catch { hints = {}; }
  }
  if (win) {
    if (hints.bitness === "32" || (hints.architecture && hints.architecture !== "x86")) return "";
    if (!hints.bitness && !/win64|wow64|x64|x86_64|amd64/.test(reported)) return "";
    return "windows";
  }
  if (mac) return hints.architecture === "arm" ? "macos" : "";
  const x86_64 = hints.architecture ? hints.architecture === "x86" && hints.bitness !== "32" : /x86_64|amd64/.test(reported);
  return x86_64 ? "linux" : "";
}
desktopPlatform().then(platform => {
  document.querySelectorAll(".download-button[data-platform]").forEach(button => {
    if (platform && button.dataset.platform === platform) button.classList.replace("button-outline", "button-primary");
  });
}).catch(() => {});

// Scroll-spy: mark the current section's header navigation link with aria-current="location".
function enableScrollSpy() {
  const navLinks = [...document.querySelectorAll('.site-header nav a[href^="#"]')];
  if (!navLinks.length || typeof IntersectionObserver !== "function") return;
  const linkById = new Map();
  navLinks.forEach(link => {
    const href = link.getAttribute?.("href") || "";
    if (href.length > 1) linkById.set(href.slice(1), link);
  });
  const sectionMap = [
    { id: "top", target: "" },
    { id: "trailer", target: "trailer" },
    { id: "restoration", target: "restoration" },
    { id: "features", target: "restoration" },
    { id: "scenarios", target: "scenarios" },
    { id: "install", target: "install" },
    { id: "credits", target: "credits" },
    { id: "dedication", target: "credits" }
  ].map(entry => ({ ...entry, element: document.querySelector(`#${entry.id}`) })).filter(entry => entry.element);
  if (!sectionMap.length) return;
  const activeElements = new Set();
  let currentId = "";
  const setCurrent = nextId => {
    if (nextId === currentId) return;
    currentId = nextId;
    const activeLink = linkById.get(nextId);
    navLinks.forEach(link => {
      if (link === activeLink) link.setAttribute("aria-current", "location");
      else link.removeAttribute("aria-current");
    });
  };
  navLinks.forEach(link => {
    link.addEventListener("click", () => {
      const href = link.getAttribute?.("href") || "";
      if (href.length > 1) setCurrent(href.slice(1));
    });
  });
  const spy = new IntersectionObserver(entries => {
    entries.forEach(entry => {
      if (entry.isIntersecting) activeElements.add(entry.target);
      else activeElements.delete(entry.target);
    });
    let chosen = null;
    for (const entry of sectionMap) {
      if (activeElements.has(entry.element)) chosen = entry.target;
    }
    if (chosen !== null) setCurrent(chosen);
  }, { rootMargin: "-18% 0px -68% 0px", threshold: 0 });
  sectionMap.forEach(entry => spy.observe(entry.element));
}
enableScrollSpy();
