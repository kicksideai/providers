<!-- SPDX-License-Identifier: MPL-2.0 -->
<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from "vue";
import { api } from "@wippy-fe/proxy";
import { useEvents, useProps } from "@wippy-fe/webcomponent-vue";
import type { DrivePickerEvents, DrivePickerProps, DriveSelection } from "../drive_folder_picker";
import { Icon } from "@iconify/vue";

type Kind = DriveSelection["kind"];
interface Folder { id: string; name: string }
interface DriveItem extends Folder { kind: Kind }
interface Location {
  action: "list_folders" | "list_shared_drives";
  label: string;
  drive_id?: string;
  parent_id?: string;
}
interface FolderPage {
  success: boolean;
  items?: Folder[];
  parent?: Folder;
  next_cursor?: Record<string, unknown>;
  error?: string;
}
interface Named extends DriveItem { connection: string; path: string }

const MY_DRIVE: Location = { action: "list_folders", label: "My Drive" };
const SHARED_DRIVES: Location = { action: "list_shared_drives", label: "Shared drives" };

const props = useProps<DrivePickerProps>();
const emit = useEvents<DrivePickerEvents>();
const uid = useId();
const connection = computed(() => props.value.config?.connection_id || "");
const selection = computed<DriveSelection | undefined>(() => {
  const { drive_selection, folder_id, file_id } = props.value.config ?? {};
  if (drive_selection !== undefined) {
    return (drive_selection?.kind === "folder" || drive_selection?.kind === "file") && drive_selection.id
      ? drive_selection : undefined;
  }
  const typed = typeof folder_id === "string" ? /^(folder|file):(.+)$/.exec(folder_id) : null;
  if (typed) return { id: typed[2], kind: typed[1] as Kind };
  if (typeof folder_id === "string" && folder_id) return { id: folder_id, kind: "folder" };
  if (typeof file_id === "string" && file_id) return { id: file_id, kind: "file" };
  return undefined;
});
const named = ref<Named>();
const naming = ref(false);
const selected = computed(() => {
  const item = named.value;
  const current = selection.value;
  return item && current && item.connection === connection.value && item.id === current.id && item.kind === current.kind ? item : undefined;
});

const choosing = ref(false);
const mode = ref<"browse" | "link">("browse");
const locations = ref<Location[]>([]);
const location = computed(() => locations.value.at(-1));
const root = computed(() => locations.value[0]?.action);
const parent = ref<Folder>();
const items = ref<Folder[]>([]);
const cursor = ref<FolderPage["next_cursor"]>();
const loading = ref(false);
const browseError = ref("");
const failedAppend = ref(false);
const driveLink = ref("");
const resolving = ref(false);
const resolved = ref<DriveItem>();
const linkError = ref("");
const list = ref<HTMLElement>();
const linkInput = ref<HTMLInputElement>();
const changeButton = ref<HTMLButtonElement>();
let browseGeneration = 0;
let resolveGeneration = 0;

const ICONS = {
  folder: "tabler:folder",
  file: "tabler:file-text",
  drive: "tabler:brand-google-drive",
  shared: "tabler:folders",
  link: "tabler:link",
  chevron: "tabler:chevron-right",
} as const;

function kindLabel(kind: Kind) {
  return kind === "file" ? "Google Drive file" : "Google Drive folder";
}

function errorMessage(cause: unknown, fallback: string) {
  const response = (cause as { response?: { data?: { error?: unknown } } } | null)?.response;
  const message = response?.data?.error;
  return typeof message === "string" ? message : cause instanceof Error ? cause.message : fallback;
}

function resetPage() {
  browseGeneration += 1;
  parent.value = undefined;
  items.value = [];
  cursor.value = undefined;
  loading.value = false;
  browseError.value = "";
}

function resetLink() {
  resolveGeneration += 1;
  resolved.value = undefined;
  resolving.value = false;
  linkError.value = "";
}

function close() {
  choosing.value = false;
  mode.value = "browse";
  locations.value = [];
  resetPage();
  driveLink.value = "";
}

watch(connection, close, { flush: "sync" });
watch(driveLink, resetLink, { flush: "sync" });
onBeforeUnmount(() => {
  browseGeneration += 1;
  resolveGeneration += 1;
});

function focusWithin(target: () => HTMLElement | undefined) {
  void nextTick(() => target()?.focus());
}

async function loadPage(append = false) {
  const target = location.value;
  if (!target || !connection.value || loading.value) return;
  const request = ++browseGeneration;
  loading.value = true;
  browseError.value = "";
  try {
    const { data } = await api.post<FolderPage>("/api/v1/google/drive-items", {
      connection_id: connection.value,
      action: target.action,
      drive_id: target.drive_id,
      parent_id: target.parent_id,
      cursor: append ? cursor.value : undefined,
    });
    if (request !== browseGeneration) return;
    if (!data.success) throw new Error(data.error || "Could not load Drive folders");
    parent.value = data.parent;
    const rows = new Map((append ? items.value : []).map(folder => [folder.id, folder]));
    for (const folder of Array.isArray(data.items) ? data.items : []) rows.set(folder.id, folder);
    items.value = [...rows.values()];
    cursor.value = data.next_cursor;
  } catch (cause) {
    if (request === browseGeneration) {
      failedAppend.value = append;
      browseError.value = errorMessage(cause, "Could not load Drive folders");
    }
  } finally {
    if (request === browseGeneration) loading.value = false;
  }
}

function go(next: Location[]) {
  mode.value = "browse";
  resetPage();
  locations.value = next;
  void loadPage();
  focusWithin(() => list.value);
}

function open() {
  choosing.value = true;
  go([MY_DRIVE]);
}

function cancel() {
  close();
  focusWithin(() => changeButton.value);
}

function openFolder(folder: Folder) {
  const current = location.value;
  if (current?.action === "list_shared_drives") {
    go([...locations.value, { action: "list_folders", label: folder.name, drive_id: folder.id }]);
  } else {
    go([...locations.value, { action: "list_folders", label: folder.name, drive_id: current?.drive_id, parent_id: folder.id }]);
  }
}

function showLink() {
  mode.value = "link";
  focusWithin(() => linkInput.value);
}

function moveFocus(event: KeyboardEvent) {
  const rows = [...(list.value?.querySelectorAll<HTMLButtonElement>(".dp-row") ?? [])];
  if (!rows.length) return;
  const index = rows.indexOf(event.target as HTMLButtonElement);
  const step = event.key === "ArrowDown" ? 1 : -1;
  const next = event.key === "Home" ? 0 : event.key === "End" ? rows.length - 1 : Math.min(Math.max(index + step, 0), rows.length - 1);
  event.preventDefault();
  rows[next].focus();
}

async function lookup(connectionId: string, value: string) {
  const { data } = await api.post<{ success: boolean; item?: DriveItem; error?: string }>(
    "/api/v1/google/drive-items", { action: "resolve", connection_id: connectionId, value },
  );
  const item = data.item;
  if (!data.success || !item || !item.id || !item.name || (item.kind !== "folder" && item.kind !== "file")) {
    throw new Error(data.error || "Could not find that Drive item");
  }
  return item;
}

watch([connection, selection], async ([connectionId, current], _, onCleanup) => {
  if (!connectionId || !current || selected.value) return;
  let active = true;
  onCleanup(() => { active = false; naming.value = false; });
  naming.value = true;
  try {
    const item = await lookup(connectionId, current.id);
    if (active && item.id === current.id) named.value = { ...item, connection: connectionId, path: "" };
  } catch { /* The saved ID stays visible when its name cannot be retrieved. */ }
  if (active) naming.value = false;
}, { immediate: true });

async function resolveDriveItem() {
  const value = driveLink.value.trim();
  if (resolving.value || !connection.value || !value) return;
  const request = ++resolveGeneration;
  resolving.value = true;
  linkError.value = "";
  resolved.value = undefined;
  try {
    const item = await lookup(connection.value, value);
    if (request === resolveGeneration) resolved.value = item;
  } catch (cause) {
    if (request === resolveGeneration) linkError.value = errorMessage(cause, "Could not find that Drive item");
  } finally {
    if (request === resolveGeneration) resolving.value = false;
  }
}

function choose(item: DriveItem, path = "") {
  named.value = { ...item, connection: connection.value, path };
  emit("config-changed", { drive_selection: { kind: item.kind, id: item.id } });
  cancel();
}

function useCurrentFolder() {
  if (!parent.value) return;
  choose({ ...parent.value, kind: "folder" }, locations.value.slice(0, -1).map(entry => entry.label).join(" / "));
}

const emptyText = computed(() => location.value?.action === "list_shared_drives"
  ? "No shared drives are available to this connection."
  : "This folder has no sub-folders. You can still use it.");
</script>

<template>
  <div class="dp">
    <div v-if="!connection" class="dp-value dp-value-off">
      <Icon :icon="ICONS.folder" aria-hidden="true" class="dp-value-ico" />
      <span class="dp-value-main"><span class="dp-value-sub">Select a Google Drive connection first.</span></span>
    </div>

    <div v-else-if="!choosing" class="dp-value" :class="selection && 'dp-value-on'" aria-live="polite">
      <Icon :icon="ICONS[selection?.kind ?? 'folder']" aria-hidden="true" class="dp-value-ico" />
      <span v-if="selection" class="dp-value-main">
        <span class="dp-value-name" data-test="selected-name">{{ selected?.name || (naming ? "Loading name…" : selection.id) }}</span>
        <span class="dp-value-sub">{{ selected?.path || kindLabel(selection.kind) }}</span>
      </span>
      <span v-else class="dp-value-main">
        <span class="dp-value-name dp-muted">No folder selected</span>
        <span class="dp-value-sub">Browse your Drive or paste a link.</span>
      </span>
      <button ref="changeButton" type="button" class="dp-btn" @click="open">{{ selection ? "Change" : "Choose folder" }}</button>
    </div>

    <div v-else class="dp-panel" role="group" :aria-label="'Choose a Drive folder'" @keydown.esc.stop="cancel">
      <div class="dp-head">
        <div class="dp-seg" role="group" aria-label="Location">
          <button type="button" class="dp-seg-btn" :aria-pressed="mode === 'browse' && root === 'list_folders'" @click="go([MY_DRIVE])">
            <Icon :icon="ICONS.drive" aria-hidden="true" />My Drive
          </button>
          <button type="button" class="dp-seg-btn" :aria-pressed="mode === 'browse' && root === 'list_shared_drives'" @click="go([SHARED_DRIVES])">
            <Icon :icon="ICONS.shared" aria-hidden="true" />Shared drives
          </button>
          <button type="button" class="dp-seg-btn" :aria-pressed="mode === 'link'" @click="showLink">
            <Icon :icon="ICONS.link" aria-hidden="true" />Paste a link
          </button>
        </div>
        <button type="button" class="dp-text-btn" @click="cancel">Cancel</button>
      </div>

      <template v-if="mode === 'browse'">
        <nav class="dp-crumbs" aria-label="Folder path">
          <template v-for="(entry, index) in locations" :key="index">
            <Icon v-if="index" :icon="ICONS.chevron" aria-hidden="true" class="dp-crumb-sep" />
            <button v-if="index < locations.length - 1" type="button" class="dp-crumb" @click="go(locations.slice(0, index + 1))">{{ entry.label }}</button>
            <span v-else class="dp-crumb dp-crumb-here" aria-current="location">{{ entry.label }}</span>
          </template>
        </nav>
        <div ref="list" class="dp-body" tabindex="-1" :aria-busy="loading" aria-label="Folders"
          @keydown.down="moveFocus" @keydown.up="moveFocus" @keydown.home="moveFocus" @keydown.end="moveFocus">
          <div v-if="browseError && !items.length" class="dp-alert" role="alert">
            <span class="dp-alert-text">{{ browseError }}</span>
            <button type="button" class="dp-text-btn" @click="loadPage(failedAppend)">Retry</button>
          </div>
          <div v-else-if="loading && !items.length" class="dp-state" role="status"><Icon icon="tabler:loader-2" class="dp-spin" aria-hidden="true" />Loading folders…</div>
          <p v-else-if="!items.length" class="dp-state">{{ emptyText }}</p>
          <ul v-else class="dp-list">
            <li v-for="folder in items" :key="folder.id">
              <button type="button" class="dp-row" @click="openFolder(folder)">
                <Icon :icon="ICONS[location?.action === 'list_shared_drives' ? 'shared' : 'folder']" aria-hidden="true" class="dp-row-ico" />
                <span class="dp-row-name">{{ folder.name }}</span>
                <Icon :icon="ICONS.chevron" aria-hidden="true" class="dp-row-go" />
              </button>
            </li>
            <li v-if="browseError" class="dp-alert" role="alert">
              <span class="dp-alert-text">{{ browseError }}</span>
              <button type="button" class="dp-text-btn" @click="loadPage(failedAppend)">Retry</button>
            </li>
          </ul>
        </div>
        <div class="dp-foot">
          <button v-if="cursor && !browseError" type="button" class="dp-btn" :disabled="loading" @click="loadPage(true)">Load more</button>
          <button type="button" class="dp-btn dp-primary" :disabled="loading || !parent" @click="useCurrentFolder">Use this folder</button>
        </div>
      </template>

      <template v-else>
        <div class="dp-body dp-link">
          <label :for="uid" class="dp-label">Drive link or ID</label>
          <div class="dp-link-row">
            <input :id="uid" ref="linkInput" v-model="driveLink" class="dp-input" type="text" spellcheck="false"
              placeholder="https://drive.google.com/drive/folders/…" :aria-describedby="uid + '-hint'" @keydown.enter.prevent="resolveDriveItem" />
            <button type="button" class="dp-btn" :disabled="resolving || !driveLink.trim()" @click="resolveDriveItem">{{ resolving ? "Finding…" : "Find" }}</button>
          </div>
          <p :id="uid + '-hint'" class="dp-hint">A link to a folder syncs its files; a link to a file syncs that file.</p>
          <p v-if="linkError" class="dp-alert" role="alert"><span class="dp-alert-text">{{ linkError }}</span></p>
          <div v-if="resolved" class="dp-value dp-value-on" aria-live="polite">
            <Icon :icon="ICONS[resolved.kind]" aria-hidden="true" class="dp-value-ico" />
            <span class="dp-value-main">
              <span class="dp-value-name">{{ resolved.name }}</span>
              <span class="dp-value-sub">{{ kindLabel(resolved.kind) }}</span>
            </span>
          </div>
        </div>
        <div class="dp-foot">
          <button type="button" class="dp-btn dp-primary" :disabled="!resolved" @click="resolved && choose(resolved)">Use this {{ resolved?.kind ?? "item" }}</button>
        </div>
      </template>
    </div>
  </div>
</template>
