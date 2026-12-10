<!-- SPDX-License-Identifier: MPL-2.0 -->
<script setup lang="ts">
import { computed, onBeforeUnmount, ref, useId, watch } from "vue";
import { api } from "@wippy-fe/proxy";
import { useEvents, useProps } from "@wippy-fe/webcomponent-vue";
import type { DrivePickerEvents, DrivePickerProps } from "../drive_folder_picker";

interface Folder { id: string; name: string }
interface DriveItem extends Folder { kind: "folder" | "file" }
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

const props = useProps<DrivePickerProps>();
const emit = useEvents<DrivePickerEvents>();
const inputId = useId();
const connection = computed(() => props.value.config?.connection_id || "");
const selectedId = computed(() => {
  const { folder_id, file_id } = props.value.config ?? {};
  return (typeof folder_id === "string" && folder_id.replace(/^(folder|file):/, "")) ||
    (typeof file_id === "string" ? file_id : "");
});
const named = ref<{ connection: string; id: string; name: string }>();
const selectedName = computed(() => {
  const item = named.value;
  return item && item.connection === connection.value && item.id === selectedId.value ? item.name : "";
});

const locations = ref<Location[]>([]);
const location = computed(() => locations.value.at(-1));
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
let browseGeneration = 0;
let resolveGeneration = 0;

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

watch(connection, () => {
  locations.value = [];
  resetPage();
  driveLink.value = "";
  resetLink();
}, { flush: "sync" });
watch(driveLink, resetLink, { flush: "sync" });
onBeforeUnmount(() => {
  browseGeneration += 1;
  resolveGeneration += 1;
});

async function loadPage(append = false) {
  const target = location.value;
  if (!target || !connection.value || loading.value) return;
  const request = ++browseGeneration;
  loading.value = true;
  browseError.value = "";
  try {
    const { data } = await api.post<FolderPage>("/api/v1/google/drive-folders", {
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

function navigate(next?: Location) {
  resetPage();
  if (next) locations.value.push(next);
  else locations.value.pop();
  void loadPage();
}

function openRoot(next: Location) {
  locations.value = [];
  navigate(next);
}

function openFolder(folder: Folder) {
  if (location.value?.action === "list_shared_drives") {
    navigate({ action: "list_folders", label: folder.name, drive_id: folder.id });
  } else {
    navigate({ action: "list_folders", label: folder.name, drive_id: location.value?.drive_id, parent_id: folder.id });
  }
}

async function lookup(connectionId: string, value: string) {
  const { data } = await api.post<{ success: boolean; item?: DriveItem; error?: string }>(
    "/api/v1/google/drive-items", { connection_id: connectionId, value },
  );
  const item = data.item;
  if (!data.success || !item || !item.id || !item.name || (item.kind !== "folder" && item.kind !== "file")) {
    throw new Error(data.error || "Could not find that Drive item");
  }
  return item;
}

watch([connection, selectedId], async ([connectionId, id], _, onCleanup) => {
  if (!connectionId || !id || selectedName.value) return;
  let active = true;
  onCleanup(() => { active = false; });
  try {
    const item = await lookup(connectionId, id);
    if (active && item.id === id) named.value = { connection: connectionId, id, name: item.name };
  } catch { /* Keep the saved ID visible when the name cannot be retrieved. */ }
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

function choose(item: DriveItem) {
  named.value = { connection: connection.value, id: item.id, name: item.name };
  const value = item.kind === "file" || props.value.config?.file_id ? `${item.kind}:${item.id}` : item.id;
  emit("config-changed", { folder_id: value });
  locations.value = [];
  resetPage();
  driveLink.value = "";
}
</script>

<template>
  <div class="drive-picker">
    <p v-if="selectedId" class="drive-selected" aria-live="polite">Selected: <strong>{{ selectedName || selectedId }}</strong></p>
    <p v-if="!connection">Select a Google Drive connection first.</p>
    <template v-else>
      <div class="drive-row">
        <button type="button" @click="openRoot({ action: 'list_folders', label: 'My Drive' })">My Drive</button>
        <button type="button" @click="openRoot({ action: 'list_shared_drives', label: 'Shared drives' })">Shared drives</button>
      </div>
      <div v-if="location" class="drive-browser" :aria-busy="loading">
        <div class="drive-row">
          <button type="button" @click="navigate()">Back</button>
          <span>{{ locations.map(entry => entry.label).join(' / ') }}</span>
        </div>
        <p v-if="browseError" role="alert">{{ browseError }}</p>
        <button v-if="browseError" type="button" @click="loadPage(failedAppend)">Retry</button>
        <p v-if="loading" role="status">Loading Drive folders…</p>
        <p v-if="!items.length && !loading && !browseError">{{ parent ? 'No subfolders' : 'No shared drives' }}</p>
        <ul v-if="items.length">
          <li v-for="folder in items" :key="folder.id">
            <button type="button" @click="openFolder(folder)">{{ folder.name }}</button>
          </li>
        </ul>
        <div class="drive-row">
          <button v-if="parent" type="button" :disabled="loading" @click="choose({ ...parent, kind: 'folder' })">Choose this folder</button>
          <button v-if="cursor && !browseError" type="button" :disabled="loading" @click="loadPage(true)">Load more</button>
        </div>
      </div>
      <label :for="inputId">Google Drive link or ID</label>
      <div class="drive-row">
        <input :id="inputId" v-model="driveLink" type="text" @keydown.enter.prevent="resolveDriveItem" />
        <button type="button" :disabled="resolving || !driveLink.trim()" @click="resolveDriveItem">{{ resolving ? 'Looking up…' : 'Look up' }}</button>
      </div>
      <p v-if="linkError" role="alert">{{ linkError }}</p>
      <div v-if="resolved" class="drive-row" aria-live="polite">
        <strong>{{ resolved.name }}</strong>
        <button type="button" @click="choose(resolved)">Choose this {{ resolved.kind }}</button>
      </div>
    </template>
  </div>
</template>
