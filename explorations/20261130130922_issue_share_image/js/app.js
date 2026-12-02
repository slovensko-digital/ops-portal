// Renders the page's share image (<template id="og-template">) in three places:
// the full 1200×630 image, a Facebook-like link card and a WhatsApp-like
// compact preview, which shows a square centre crop.

const SAMPLES = [
  { photo: "grafity", title: "Sprejerské nápisy na fasáde pri podchode", place: "Bratislava – Petržalka", state: "V riešení",
    description: "Celá stena pri vstupe do podchodu je posprejovaná, nápisy pribúdajú každý týždeň." },
  { photo: "vrak", title: "Vrak auta na parkovisku pri škole už pol roka", place: "Košice – Sídlisko KVP", state: "Zaslaný zodpovednému",
    description: "Auto bez ŠPZ stojí na parkovisku pri ZŠ od jari, deti sa v ňom hrajú." },
  { photo: "lavicka", title: "Rozbitá lavička v parku", place: "Trnava", state: "Vyriešený",
    description: "Lavičke pri fontáne chýbajú dve dosky na sedenie." },
  { photo: "lampa", title: "Nefunkčné verejné osvetlenie na celej Hlavnej ulici od križovatky s Mlynskou až po autobusovú zastávku pri pošte", place: "Nitra", state: "Neriešený",
    description: "Už tri týždne nesvieti ani jedna lampa, večer je ulica úplne potme." },
  { photo: "zabradlie", title: "Zhrdzavené a uvoľnené zábradlie pri schodoch k nábrežiu", place: "Žilina", state: "Čakajúci",
    description: "Zábradlie sa pri opretí hýbe, hrozí pád zo schodov." },
  { photo: "cyklostojan", title: "Poškodený cyklostojan pred knižnicou", place: "Prešov", state: "Zaslaný zodpovednému",
    description: "Polovica stojanov je ohnutá, bicykel sa nedá zamknúť." },
];

const parameterize = (s) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/(^-|-$)/g, "");
const photoUrl = (name) => `assets/img/${name}.jpg`;

function buildImage(sample) {
  const og = document.getElementById("og-template").content.firstElementChild.cloneNode(true);
  og.querySelectorAll("[data-og=photo]").forEach((img) => { img.src = photoUrl(sample.photo); });
  og.querySelectorAll("[data-og=title]").forEach((el) => { el.textContent = sample.title; });
  og.querySelectorAll("[data-og=place]").forEach((el) => { el.textContent = sample.place; });
  og.querySelectorAll("[data-og=state]").forEach((el) => {
    el.textContent = sample.state;
    el.classList.add(`state-${parameterize(sample.state)}`);
  });
  return og;
}

// width/height: size of the visible frame; the 1200×630 image is scaled to
// cover it and centred, like a client cropping the preview.
function frame(sample, width, height) {
  const scale = Math.max(width / 1200, height / 630);
  const el = document.createElement("div");
  el.className = "og-frame";
  el.style.width = `${width}px`;
  el.style.height = `${height}px`;
  const og = buildImage(sample);
  og.style.setProperty("--s", scale);
  og.style.left = `${(width - 1200 * scale) / 2}px`;
  og.style.top = `${(height - 630 * scale) / 2}px`;
  el.append(og);
  return el;
}

function render(sample) {
  const pageTitle = `${sample.title} – ${sample.place}`;
  const full = document.getElementById("og-full");
  const width = Math.min(full.parentElement.clientWidth, 940);
  full.replaceChildren(frame(sample, width, Math.round(width * 630 / 1200)));
  full.firstElementChild.classList.add("og-full");

  document.getElementById("og-fb-image").replaceChildren(frame(sample, 500, 262));
  document.getElementById("og-fb-title").textContent = pageTitle;
  document.getElementById("og-fb-desc").textContent = sample.description;

  document.getElementById("og-chat-image").replaceChildren(frame(sample, 88, 88));
  document.getElementById("og-chat-title").textContent = pageTitle;
}

function init() {
  const picker = document.getElementById("og-samples");
  let current = Number(new URLSearchParams(location.search).get("sample") || 0);

  SAMPLES.forEach((sample, i) => {
    const button = document.createElement("button");
    button.type = "button";
    button.title = sample.title;
    button.setAttribute("aria-label", sample.title);
    button.innerHTML = `<img src="${photoUrl(sample.photo)}" alt="">`;
    button.addEventListener("click", () => select(i));
    picker.append(button);
  });

  function select(i) {
    current = i;
    picker.querySelectorAll("button").forEach((b, j) => b.setAttribute("aria-pressed", String(j === i)));
    // Keep the chosen sample when switching options in the top bar.
    document.querySelectorAll(".proto-bar a[href$='.html']").forEach((a) => {
      if (a.getAttribute("href") !== "index.html") a.search = `?sample=${i}`;
    });
    history.replaceState(null, "", `?sample=${i}`);
    render(SAMPLES[i]);
  }

  window.addEventListener("resize", () => render(SAMPLES[current]));
  select(SAMPLES[current] ? current : 0);
}

init();
