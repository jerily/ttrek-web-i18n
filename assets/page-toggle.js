// The normal page binds one button. The placement renderer and DOM walk start
// only after the editor explicitly enters edit mode.
const toggle = document.getElementById("ttrek-i18n-page-toggle");
if (toggle) {
  let editor;
  toggle.addEventListener("click", async () => {
    toggle.disabled = true;
    try {
      if (editor) {
        if (await editor.close()) editor = undefined;
      } else {
        const { openEditor } = await import("./page-editor.js");
        editor = await openEditor(toggle);
        toggle.parentNode.querySelector("[data-i18n-error]")?.remove();
      }
    } catch (error) {
      let status = toggle.parentNode.querySelector("[data-i18n-error]");
      if (!status) {
        status = document.createElement("span");
        status.dataset.i18nError = "";
        status.setAttribute("role", "alert");
        toggle.after(status);
      }
      status.textContent = error.message;
    } finally { toggle.disabled = false; }
  });
}
