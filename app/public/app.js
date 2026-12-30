// Shared client-side helpers. No DB access from the browser — every call
// goes through the Node API in server.js (credentials stay server-side).
const $ = (s, el) => (el || document).querySelector(s);
const $$ = (s, el) => [...(el || document).querySelectorAll(s)];

async function api(path, opts = {}) {
  const r = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    credentials: "same-origin",
    ...opts,
  });
  let body = null;
  try { body = await r.json(); } catch { /* empty body */ }
  if (!r.ok) throw Object.assign(new Error((body && body.error) || "request_failed"),
    { status: r.status, body });
  return body;
}

function show(el, text, ok) {
  const m = document.createElement("div");
  m.className = "msg " + (ok ? "ok" : "err");
  m.textContent = text;
  el.appendChild(m);
  return m;
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  }[c]));
}

// Guarded pharmacy pages: bounce to login when the session is missing.
async function requirePharmacy(onOk) {
  try {
    const me = await api("/api/pharmacy/me");
    onOk(me);
  } catch (e) {
    if (e.status === 401) location.href = "/login.html";
    else location.href = "/login.html";
  }
}


// ---------- smart cart (browser storage, prices re-checked by server) ----
function getCart() {
  try { return JSON.parse(localStorage.getItem("dawaya_cart") || "[]"); }
  catch { return []; }
}
function saveCart(cart) {
  localStorage.setItem("dawaya_cart", JSON.stringify(cart));
  updateCartBadge();
}
function addToCart(item) {
  const cart = getCart();
  const found = cart.find((x) => x.pharmacy_id === item.pharmacy_id &&
    x.medicine_id === item.medicine_id);
  if (found) found.quantity = Math.min(found.stock_quantity || 100,
    found.quantity + (item.quantity || 1));
  else cart.push({ ...item, quantity: item.quantity || 1 });
  saveCart(cart);
  return cart;
}
function cartTotal(cart) {
  return Math.round(cart.reduce((sum, x) => sum + x.price * x.quantity, 0) * 100) / 100;
}
function updateCartBadge() {
  const count = getCart().reduce((n, x) => n + x.quantity, 0);
  $$("[data-cart-count]").forEach((el) => {
    el.textContent = count ? " (" + count + ")" : "";
  });
}

// ---------- Arabic / English toggle ---------------------------------------
const AR = {
  "Home": "الرئيسية", "Search medicines": "بحث عن دواء",
  "Client register": "تسجيل عميل", "Client login": "دخول العميل",
  "My orders": "طلباتي", "Cart": "السلة", "My cards": "بطاقاتي",
  "Pharmacy registration": "تسجيل صيدلية", "Pharmacy login": "دخول الصيدلية",
  "Dashboard": "لوحة التحكم", "Profile": "الملف الشخصي",
  "Inventory": "المخزون", "Log out": "تسجيل الخروج",
  "Find your medicine, order it from a nearby pharmacy":
    "اعثر على دوائك واطلبه من صيدلية قريبة",
  "Search a medicine →": "ابحث عن دواء ←",
  "Create client account": "إنشاء حساب عميل",
  "How it works": "كيف يعمل الموقع",
  "1. Choose location": "١. اختر المكان",
  "2. Search the medicine": "٢. ابحث عن الدواء",
  "3. Compare pharmacies": "٣. قارن بين الصيدليات",
  "4. Place your order": "٤. اعمل طلبك",
  "For pharmacies": "للصيدليات",
  "Register your pharmacy": "سجل صيدليتك",
  "Manage inventory & orders": "إدارة المخزون والطلبات",
  "Medicine search": "بحث عن دواء", "Governorate": "المحافظة",
  "District": "الحي", "Medicine name": "اسم الدواء",
  "Search available pharmacies": "ابحث عن الصيدليات المتاحة",
  "Create a client account": "إنشاء حساب عميل",
  "Full name": "الاسم بالكامل", "Email (login)": "البريد الإلكتروني",
  "Email": "البريد الإلكتروني", "Phone": "رقم الهاتف",
  "Delivery address": "عنوان التوصيل", "Password": "كلمة المرور",
  "Password (min 8 characters)": "كلمة المرور (٨ حروف على الأقل)",
  "Register": "تسجيل", "Log in": "دخول",
  "Client login": "دخول العميل", "My orders": "طلباتي",
  "Shopping cart": "سلة التسوق", "Checkout": "إتمام الطلب",
  "Cash on delivery": "الدفع نقدًا عند التوصيل",
  "Pay by card": "الدفع بالبطاقة",
  "Place order": "تأكيد الطلب", "Total": "الإجمالي",
  "Quantity": "الكمية", "Order now": "اطلب الآن",
  "Add to cart": "أضف إلى السلة", "Remove": "حذف",
  "My cards": "بطاقاتي", "Add a card": "إضافة بطاقة",
  "Cardholder name": "اسم صاحب البطاقة", "Card number": "رقم البطاقة",
  "Expiry month": "شهر الانتهاء", "Expiry year": "سنة الانتهاء",
  "Save card": "حفظ البطاقة",
  "Register your pharmacy": "سجل صيدليتك",
  "Pharmacy name": "اسم الصيدلية", "Address": "العنوان",
  "Pharmacy login": "دخول الصيدلية",
  "Incoming orders": "الطلبات الواردة",
  "Your pharmacy": "صيدليتك",
  "Most stocked medicines": "الأدوية الأكثر مخزونًا",
  "Medicine inventory": "مخزون الأدوية",
  "Update your profile": "تحديث بيانات الصيدلية",
  "Save profile": "حفظ البيانات",
};
function applyLanguage(lang) {
  localStorage.setItem("dawaya_lang", lang);
  document.documentElement.lang = lang === "ar" ? "ar" : "en";
  document.documentElement.dir = lang === "ar" ? "rtl" : "ltr";
  if (lang !== "ar") return;
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  const nodes = [];
  while (walker.nextNode()) nodes.push(walker.currentNode);
  for (const node of nodes) {
    const key = node.textContent.trim();
    if (AR[key]) node.textContent = node.textContent.replace(key, AR[key]);
  }
  $$("input[placeholder]").forEach((el) => {
    if (AR[el.placeholder]) el.placeholder = AR[el.placeholder];
  });
}
function initLanguageToggle() {
  const nav = $(".nav");
  if (!nav) return;
  const btn = document.createElement("button");
  btn.className = "btn small secondary";
  const current = localStorage.getItem("dawaya_lang") || "en";
  btn.textContent = current === "ar" ? "English" : "عربي";
  btn.addEventListener("click", () => {
    const next = (localStorage.getItem("dawaya_lang") || "en") === "ar" ? "en" : "ar";
    localStorage.setItem("dawaya_lang", next);
    location.reload();
  });
  nav.appendChild(btn);
  applyLanguage(current);
}
document.addEventListener("DOMContentLoaded", () => {
  initLanguageToggle();
  updateCartBadge();
});
