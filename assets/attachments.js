// Collect successive selections from the shared single-file picker into one form field.
for (const group of document.querySelectorAll("[data-forum-attachments]")) {
  const selection = group.querySelector("[data-file-selection]");
  const list = group.querySelector("[data-selected-files]");
  const status = group.querySelector("[data-file-status]");
  const files = new Set();
  const field = document.createElement("input");
  field.type = "hidden";
  field.name = selection.name;
  selection.removeAttribute("name");
  group.append(field);

  function sync() {
    field.value = Array.from(files).join(",");
    field.disabled = files.size === 0;
    list.hidden = files.size === 0;
  }

  selection.addEventListener("change", () => {
    const id = selection.value;
    if (!id) return;
    const choices = group.querySelector("[data-file-choices]");
    if (choices) choices.selectedIndex = 0;
    if (files.has(id)) {
      status.textContent = "This file is already selected.";
      return;
    }
    if (files.size >= 16) {
      status.textContent = "You can attach up to 16 files.";
      return;
    }

    const name = selection.dataset.filename;
    const item = document.createElement("li");
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = "Remove";
    remove.setAttribute("aria-label", "Remove " + name);
    remove.addEventListener("click", () => {
      files.delete(id);
      item.remove();
      sync();
      status.textContent = name + " removed.";
    });

    files.add(id);
    item.append(name + " ", remove);
    list.append(item);
    sync();
  });
  sync();
}
