const root = document.documentElement;
const docs = document.querySelector("#docs iframe");

const show = (layout) => {
  root.dataset.layout = layout;
  localStorage.setItem("playground-layout", layout);
  if (layout !== "app") localStorage.setItem("playground-split", layout);
  if (layout !== "app" && !docs.src) docs.src = "/docs/";
  document.querySelectorAll("#bar [data-layout]").forEach((b) => b.setAttribute("aria-pressed", b.dataset.layout === layout));
};

document.querySelector("#bar").addEventListener("click", (e) => e.target.dataset.layout && show(e.target.dataset.layout));
document.querySelector("#fold").addEventListener("click", () => show(localStorage.getItem("playground-split") || "side"));
show(localStorage.getItem("playground-layout") || "app");
