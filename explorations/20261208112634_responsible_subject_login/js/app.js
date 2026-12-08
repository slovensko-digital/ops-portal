// Simulates the login flows of one option page. No server: the users below stand in for the database.
const USERS = {
  "podatelna@malacky.sk": { rs: "Mesto Malacky" },
  "jan.novak@rajec.sk": { rs: "Obec Rajec" },
  "jana.kovacova@gmail.com": { password: "heslo1234" },
};

const option = document.body.dataset.option; // 0, a, a2, b, c, d
const screens = [...document.querySelectorAll("[data-screen]")];
const payload = document.getElementById("proto-payload");
const stack = ["login"];
let lastEmail = "";
let lastRs = "";

// ---------- screens ----------

function show(name) {
  screens.forEach((s) => (s.hidden = s.dataset.screen !== name));
  const screen = screens.find((s) => s.dataset.screen === name);
  screen.querySelectorAll("[data-slot=email]").forEach((el) => (el.textContent = lastEmail));
  screen.querySelectorAll("[data-slot=rs]").forEach((el) => (el.textContent = lastRs));
  screen.querySelectorAll("[data-slot-value=email]").forEach((el) => (el.value = lastEmail));
  screen.querySelectorAll('input[type=email]:not([data-slot-value])').forEach((el) => {
    if (!el.value) el.value = lastEmail;
  });
  screen.querySelectorAll("form").forEach(clearErrors);
  const focusable = screen.querySelector('input:not([type=hidden]):not([hidden]):not([type=submit])');
  if (focusable && !focusable.closest("[hidden]")) focusable.focus({ preventScroll: true });
  window.scrollTo(0, 0);
}

function go(name) {
  if (name === "back") {
    if (stack.length > 1) stack.pop();
    show(stack[stack.length - 1]);
    return;
  }
  if (name === "login") stack.length = 0;
  stack.push(name);
  show(name);
}

// ---------- flash, field errors, payload ----------

function flash(color, text) {
  document.querySelector(".flash-message-container")?.remove();
  const box = document.createElement("div");
  box.className = "flash-message-container";
  box.innerHTML = `<div class="flash-messages ${color}"><figure></figure><div></div></div>`;
  box.querySelector(".flash-messages > div").textContent = text;
  box.addEventListener("click", () => box.remove());
  document.body.append(box);
  setTimeout(() => box.remove(), 6000);
}

function clearErrors(form) {
  form.querySelectorAll(".error-message").forEach((el) => el.remove());
  form.querySelectorAll("[aria-invalid]").forEach((el) => el.removeAttribute("aria-invalid"));
}

function fieldError(form, name, html) {
  const input = form.querySelector(`[name=${name}]`);
  const span = document.createElement("span");
  span.className = "error-message";
  span.id = `${input.id}_error_message`;
  span.innerHTML = html;
  input.setAttribute("aria-invalid", "true");
  input.setAttribute("aria-describedby", span.id);
  input.closest(".form-item-wrapper").append(span);
  input.focus();
}

function request(method, path, params, result) {
  const body = Object.entries(params)
    .map(([k, v]) => `${k}=${k === "password" ? "•".repeat(v.length) : v}`)
    .join("&");
  payload.textContent = `${method} ${path}${body ? `  ${body}` : ""}\n→ ${result}`;
}

// ---------- the account of a municipality, per option ----------

// What the password form and the reset form say for a municipality email.
function rsError(form, kind) {
  const linkTo = { a: "rs", b: "samospravy" }[option];
  if (option === "a2") {
    selectTab("rs", true);
    const rsForm = document.querySelector("#panel-rs form");
    fieldError(rsForm, "email", "Toto je účet samosprávy, prihlasuje sa bez hesla. Pošlite si prihlasovací odkaz.");
    return;
  }
  fieldError(form, "email",
    `Toto je účet samosprávy, prihlasuje sa bez hesla. <a href="#" data-go="${linkTo}">Prihlásenie pre samosprávy</a>`);
}

// ---------- forms ----------

const handlers = {
  login(form, email) {
    const password = form.password.value;
    const user = USERS[email];
    if (!user) {
      request("POST", "/login", { email, password }, "401, Účet s týmto emailom neexistuje.");
      fieldError(form, "email", "Účet s týmto emailom neexistuje.");
      return flash("red", "Prihlásenie bolo neúspešné.");
    }
    if (user.rs) {
      if (option === "0") {
        request("POST", "/login", { email, password }, "403, before_login_attempt: User::ResponsibleSubject");
        fieldError(form, "email", "Pre tento účet je povolené prihlásenie iba cez email.");
        return flash("red", "Pre tento účet je povolené prihlásenie iba cez email.");
      }
      if (option === "c" || option === "d") {
        request("POST", "/login", { email, password }, "200, obrazovka účtu samosprávy, email sa zatiaľ neposiela");
        return go("rs-detected");
      }
      request("POST", "/login", { email, password }, "403, chyba s odkazom na prihlásenie samosprávy");
      return rsError(form, "login");
    }
    if (password !== user.password) {
      request("POST", "/login", { email, password }, "401, nesprávne heslo");
      fieldError(form, "password", "Zadali ste nesprávne heslo. Skúste znova.");
      return flash("red", "Prihlásenie bolo neúspešné.");
    }
    request("POST", "/login", { email, password }, "302, prihlásený");
    flash("green", "Prihlásenie bolo úspešné.");
    go("logged-in");
  },

  link(form, email) {
    const user = USERS[email];
    if (!user) {
      request("POST", "/email-auth-request", { email }, "302 /, účet neexistuje");
      if (option === "0") {
        flash("red", "Pri žiadosti o prihlasovací odkaz nastala chyba.");
        return go("home");
      }
      return fieldError(form, "email", "Účet s týmto emailom neexistuje.");
    }
    if (option === "0") {
      request("POST", "/email-auth-request", { email }, "302 /, RodauthMailer.email_auth");
      flash("green", "Email s prihlasovacím odkazom bol odoslaný.");
      return go("home");
    }
    request("POST", "/email-auth-request", { email }, "302 /skontrolujte-email, RodauthMailer.email_auth");
    go("sent");
  },

  reset(form, email) {
    const user = USERS[email];
    if (!user) {
      request("POST", "/reset-password-request", { email }, "401, Účet s týmto emailom neexistuje.");
      return fieldError(form, "email", "Účet s týmto emailom neexistuje.");
    }
    if (user.rs && option !== "0") {
      if (option === "c" || option === "d") {
        request("POST", "/reset-password-request", { email }, "200, obrazovka účtu samosprávy, odkaz na zmenu hesla sa neposiela");
        return go("rs-detected");
      }
      request("POST", "/reset-password-request", { email }, "403, účty samospráv nemajú heslo");
      if (option === "a2") {
        go("login");
        return rsError(document.querySelector("#panel-rs form"), "reset");
      }
      return rsError(form, "reset");
    }
    request("POST", "/reset-password-request", { email }, "302 /, RodauthMailer.reset_password");
    flash("green", "Zaslali sme Vám email s odkazom na zmenu hesla.");
    go("home");
  },

  identify(form, email) {
    const user = USERS[email];
    if (!user) {
      request("POST", "/login", { email }, "401, Účet s týmto emailom neexistuje.");
      return fieldError(form, "email", 'Účet s týmto emailom neexistuje. <a href="#">Vytvoriť účet</a>');
    }
    request("POST", "/login", { email }, user.rs ? "200, účet samosprávy" : "200, krok 2: heslo");
    go(user.rs ? "rs-detected" : "password");
  },
};

document.addEventListener("submit", (event) => {
  const form = event.target.closest("form[data-form]");
  if (!form) return;
  event.preventDefault();
  clearErrors(form);
  const email = (form.email?.value || "").trim().toLowerCase();
  lastEmail = email;
  lastRs = USERS[email]?.rs || "";
  handlers[form.dataset.form](form, email);
});

document.addEventListener("click", (event) => {
  const goTo = event.target.closest("[data-go]");
  if (goTo) {
    event.preventDefault();
    const email = goTo.closest("section")?.querySelector("input[type=email]")?.value.trim().toLowerCase();
    if (email) lastEmail = email;
    return go(goTo.dataset.go);
  }
  if (event.target.closest("[data-send-link]")) {
    request("POST", "/email-auth-request", { email: lastEmail }, "302 /skontrolujte-email, RodauthMailer.email_auth");
    return go("sent");
  }
  const sso = event.target.closest("[data-sso]");
  if (sso) request("POST", `/auth/${sso.dataset.sso}`, {}, `presmerovanie na ${sso.dataset.sso}, mimo prototypu`);
});

// ---------- A2: tabs Občan / Samospráva ----------

const tabs = [...document.querySelectorAll("[role=tab]")];

function selectTab(name, focusPanel = false) {
  tabs.forEach((tab) => {
    const selected = tab.id === `tab-${name}`;
    tab.setAttribute("aria-selected", selected);
    tab.tabIndex = selected ? 0 : -1;
    document.getElementById(tab.getAttribute("aria-controls")).hidden = !selected;
  });
  localStorage.setItem("proto-rs-login-tab", name);
  if (focusPanel) {
    const input = document.querySelector(`#panel-${name} input[type=email]`);
    if (input && lastEmail) input.value = lastEmail;
  }
}

if (tabs.length) {
  tabs.forEach((tab) => tab.addEventListener("click", () => selectTab(tab.id.replace("tab-", ""), true)));
  document.querySelector("[role=tablist]").addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight"].includes(event.key)) return;
    const next = tabs.find((tab) => tab.getAttribute("aria-selected") !== "true");
    selectTab(next.id.replace("tab-", ""));
    next.focus();
  });
  selectTab(localStorage.getItem("proto-rs-login-tab") || "citizen");
}

// Esc closes the flash, like a click.
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") document.querySelector(".flash-message-container")?.remove();
});
