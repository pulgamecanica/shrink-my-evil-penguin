// Links to other sites open in a new tab: inside the playground the docs are framed, and GitHub refuses to be framed
document$.subscribe(() => {
  for (const link of document.querySelectorAll("a[href]")) {
    if (link.host && link.host !== location.host) Object.assign(link, { target: "_blank", rel: "noopener" });
  }
});
