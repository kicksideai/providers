// SPDX-License-Identifier: MPL-2.0
import { WippyVueElement, define } from "@wippy-fe/webcomponent-vue";
import type { WippyElementConfig } from "@wippy-fe/webcomponent-vue";
import Root from "./app/DriveFolderPicker.vue";
import styles from "./drive_folder_picker.css?inline";

export interface DriveSelection {
  kind: "folder" | "file";
  id: string;
}

export interface DrivePickerProps {
  config?: {
    connection_id?: string;
    drive_selection?: DriveSelection;
    folder_id?: string;
    file_id?: string;
  };
}

export interface DrivePickerEvents {
  "config-changed": { drive_selection: DriveSelection };
}

class DriveFolderPickerElement extends WippyVueElement<DrivePickerProps, DrivePickerEvents> {
  static get wippyConfig(): WippyElementConfig<DrivePickerProps> {
    return {
      propsSchema: { type: "object", properties: { config: { type: "object", default: {} } } },
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: styles,
    };
  }

  static get vueConfig() {
    return { rootComponent: Root };
  }
}

export async function webComponent() {
  return DriveFolderPickerElement;
}

define(import.meta.url, DriveFolderPickerElement);
