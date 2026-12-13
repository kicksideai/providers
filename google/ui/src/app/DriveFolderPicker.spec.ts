// SPDX-License-Identifier: MPL-2.0
import { flushPromises } from "@vue/test-utils";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { webComponent, type DrivePickerProps } from "../drive_folder_picker";

const { post } = vi.hoisted(() => ({ post: vi.fn() }));
vi.mock("@wippy-fe/proxy", () => ({
  api: { post },
  define: vi.fn(),
  hostCss: { themeConfigUrl: "theme.css" },
  loadCss: vi.fn().mockResolvedValue(""),
  config: {},
  host: {},
  on: vi.fn(),
  addIcons: vi.fn(),
  applyThemeMode: vi.fn(),
}));

const tag = "kickside-google-drive-folder-picker";
const items = "/api/v1/google/drive-items";

beforeAll(async () => {
  // Happy DOM does not implement the ElementInternals state set.
  if (!HTMLElement.prototype.attachInternals) {
    Object.defineProperty(HTMLElement.prototype, "attachInternals", { value: () => ({ states: new Set() }) });
  }
  customElements.define(tag, await webComponent());
});
afterEach(() => { document.body.replaceChildren(); post.mockReset(); });

async function mountPicker(config: DrivePickerProps["config"] = {}) {
  const element = document.createElement(tag);
  const change = vi.fn();
  element.addEventListener("config-changed", event => change((event as CustomEvent).detail));
  const setConfig = (value: DrivePickerProps["config"]) => element.setAttribute("config", JSON.stringify(value));
  setConfig(config);
  document.body.append(element);
  await flushPromises();
  return { root: element.shadowRoot!, change, setConfig };
}

function button(root: ShadowRoot, label: string) {
  const result = [...root.querySelectorAll("button")].find(node => node.textContent?.trim() === label);
  if (!result) throw new Error(`Missing button ${label}`);
  return result;
}

function crumbs(root: ShadowRoot) {
  return [...root.querySelectorAll(".dp-crumb")].map(node => node.textContent?.trim());
}

function selectedRow(root: ShadowRoot) {
  const row = root.querySelector(".dp-value")!;
  return { name: row.querySelector(".dp-value-name")?.textContent, sub: row.querySelector(".dp-value-sub")?.textContent };
}

function paste(root: ShadowRoot, value: string) {
  const input = root.querySelector("input")!;
  input.value = value;
  input.dispatchEvent(new Event("input"));
}

describe("Google Drive folder field editor", () => {
  it("uses the live connection, browses My Drive, and submits the typed folder selection", async () => {
    const next = { page_token: "next-page" };
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [], next_cursor: next } });
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [{ id: "design", name: "Design" }] } });
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "design", name: "Design" }, items: [] } });
    const { root, change, setConfig } = await mountPicker();
    setConfig({ connection_id: "current" });
    await flushPromises();
    expect(selectedRow(root)).toEqual({ name: "No folder selected", sub: "Browse your Drive or paste a link." });
    expect(post).not.toHaveBeenCalled();
    button(root, "Choose folder").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ connection_id: "current", action: "list_folders" }));
    expect(button(root, "My Drive").getAttribute("aria-pressed")).toBe("true");
    expect(root.textContent).toContain("This folder has no sub-folders");
    button(root, "Load more").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ cursor: next }));
    button(root, "Design").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ parent_id: "design" }));
    expect(crumbs(root)).toEqual(["My Drive", "Design"]);
    expect(root.querySelector("[aria-current=location]")?.textContent).toBe("Design");
    button(root, "Use this folder").click();
    expect(change).toHaveBeenCalledExactlyOnceWith({ drive_selection: { kind: "folder", id: "design" } });
    setConfig({ connection_id: "current", drive_selection: { kind: "folder", id: "design" } });
    await flushPromises();
    expect(selectedRow(root)).toEqual({ name: "Design", sub: "My Drive" });
    expect(root.querySelector(".dp-panel")).toBeNull();
    expect(post).toHaveBeenCalledTimes(3);
  });

  it("browses with Auto-select default without saving a connection override", async () => {
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [] } });
    const { root, change } = await mountPicker();
    button(root, "Choose folder").click();
    await flushPromises();
    expect(post).toHaveBeenCalledWith(items, expect.objectContaining({ connection_id: undefined, action: "list_folders" }));
    button(root, "Use this folder").click();
    expect(change).toHaveBeenCalledExactlyOnceWith({ drive_selection: { kind: "folder", id: "root-id" } });
  });

  it("browses a shared drive, returns through the breadcrumb, and cancels without a change", async () => {
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [] } });
    post.mockResolvedValueOnce({ data: { success: true, items: [{ id: "shared", name: "Engineering" }] } });
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "shared", name: "Engineering" }, items: [] } });
    post.mockResolvedValueOnce({ data: { success: true, items: [{ id: "shared", name: "Engineering" }] } });
    const { root, change } = await mountPicker({ connection_id: "current" });
    button(root, "Choose folder").click();
    await flushPromises();
    button(root, "Shared drives").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ action: "list_shared_drives" }));
    expect(button(root, "Use this folder").disabled).toBe(true);
    button(root, "Engineering").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ action: "list_folders", drive_id: "shared" }));
    expect(root.textContent).toContain("This folder has no sub-folders");
    button(root, "Shared drives").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, expect.objectContaining({ action: "list_shared_drives" }));
    expect(crumbs(root)).toEqual(["Shared drives"]);
    button(root, "Cancel").click();
    await flushPromises();
    expect(root.querySelector(".dp-panel")).toBeNull();
    expect(change).not.toHaveBeenCalled();
  });

  it("shows loading, retries a failed page, and moves through folders with the keyboard", async () => {
    let finish!: (response: unknown) => void;
    post.mockImplementationOnce(() => new Promise(resolve => { finish = resolve; }));
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [{ id: "a", name: "A" }, { id: "b", name: "B" }] } });
    const { root } = await mountPicker({ connection_id: "current" });
    button(root, "Choose folder").click();
    await flushPromises();
    expect(root.querySelector('[role="status"]')?.textContent).toBe("Loading folders…");
    finish(Promise.reject({ response: { data: { error: "Drive is unavailable" } } }));
    await flushPromises();
    expect(root.querySelector('[role="alert"]')?.textContent).toContain("Drive is unavailable");
    button(root, "Retry").click();
    await flushPromises();
    const rows = [...root.querySelectorAll<HTMLButtonElement>(".dp-row")];
    expect(rows.map(row => row.textContent?.trim())).toEqual(["A", "B"]);
    rows[0].focus();
    rows[0].dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(root.activeElement).toBe(rows[1]);
    rows[1].dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    await flushPromises();
    expect(root.querySelector(".dp-panel")).toBeNull();
  });

  it.each(["file", "folder"] as const)("shows the saved item and resolves a replacement %s link", async kind => {
    post.mockResolvedValueOnce({ data: { success: true, item: { id: "old", name: "Old plan", kind: "file" } } });
    const { root, change, setConfig } = await mountPicker({ connection_id: "current", file_id: "old" });
    expect(post).toHaveBeenLastCalledWith(items, { action: "resolve", connection_id: "current", value: "old" });
    expect(selectedRow(root)).toEqual({ name: "Old plan", sub: "Google Drive file" });
    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [] } });
    button(root, "Change").click();
    await flushPromises();
    button(root, "Paste a link").click();
    await flushPromises();
    post.mockClear();
    post.mockResolvedValueOnce({ data: { success: true, item: { id: "new", name: "New plan", kind } } });
    const link = kind === "file" ? "https://docs.google.com/document/d/new/edit" : "https://drive.google.com/drive/folders/new";
    paste(root, ` ${link} `);
    await flushPromises();
    expect(button(root, "Use this item").disabled).toBe(true);
    button(root, "Find").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, { action: "resolve", connection_id: "current", value: link });
    expect(root.querySelector(".dp-link .dp-value-name")?.textContent).toBe("New plan");
    expect(change).not.toHaveBeenCalled();
    button(root, `Use this ${kind}`).click();
    expect(change).toHaveBeenCalledExactlyOnceWith({ drive_selection: { kind, id: "new" } });
    setConfig({ connection_id: "current", file_id: "old", drive_selection: { kind, id: "new" } });
    await flushPromises();
    expect(selectedRow(root)).toEqual({ name: "New plan", sub: kind === "file" ? "Google Drive file" : "Google Drive folder" });
  });

  it("discards responses for a previous connection and keeps later lookup errors visible", async () => {
    let finishBrowse!: (response: unknown) => void;
    let finishLookup!: (response: unknown) => void;
    post.mockImplementationOnce(() => new Promise(resolve => { finishBrowse = resolve; }));
    post.mockImplementationOnce(() => new Promise(resolve => { finishLookup = resolve; }));
    const { root, setConfig, change } = await mountPicker({ connection_id: "old" });
    button(root, "Choose folder").click();
    await flushPromises();
    button(root, "Paste a link").click();
    await flushPromises();
    paste(root, "old-item");
    await flushPromises();
    button(root, "Find").click();
    setConfig({ connection_id: "new" });
    finishBrowse({ data: { success: true, items: [{ id: "old", name: "Old folder" }] } });
    finishLookup({ data: { success: true, item: { id: "old", name: "Old file", kind: "file" } } });
    await flushPromises();
    expect(root.textContent).not.toContain("Old folder");
    expect(root.textContent).not.toContain("Old file");
    expect(root.querySelector(".dp-panel")).toBeNull();
    expect(change).not.toHaveBeenCalled();

    post.mockResolvedValueOnce({ data: { success: true, parent: { id: "root-id", name: "My Drive" }, items: [] } });
    post.mockRejectedValueOnce({ response: { data: { error: "Drive access denied" } } });
    button(root, "Choose folder").click();
    await flushPromises();
    button(root, "Paste a link").click();
    await flushPromises();
    paste(root, "new-item");
    await flushPromises();
    button(root, "Find").click();
    await flushPromises();
    expect(post).toHaveBeenLastCalledWith(items, { action: "resolve", connection_id: "new", value: "new-item" });
    expect(root.querySelector('[role="alert"]')?.textContent).toBe("Drive access denied");
  });
});
