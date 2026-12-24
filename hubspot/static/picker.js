import { W as r, l as o, P as i } from "./wc-runtime-CXuW82rJ.js";
import { define as s } from "@wippy-fe/proxy";
const p = ":host,.hs{--hs-bg: var(--p-content-background);--hs-surface: color-mix(in srgb, var(--p-text-color) 5%, var(--p-content-background));--hs-border: var(--p-content-border-color);--hs-text: var(--p-text-color);--hs-muted: var(--p-text-muted-color);--hs-primary: var(--p-primary-color);--hs-danger: var(--p-danger-500);font-family:Inter,system-ui,-apple-system,sans-serif;color:var(--hs-text)}.hs{display:flex;flex-direction:column;gap:12px}.hs-field{display:flex;flex-direction:column;gap:4px;font-size:13px}.hs-field>span{color:var(--hs-muted)}.hs-field wc-connection-picker,.hs-field .p-select{width:100%}.hs-field wc-connection-picker{display:block;min-height:36px}.hs-field .p-select{padding:8px 10px;border:1px solid var(--hs-border);border-radius:8px;background:var(--hs-bg);color:var(--hs-text);font-size:14px}.hs-hint{margin:0;font-size:13px;color:var(--hs-muted)}.hs-error{margin:0;font-size:13px;color:var(--hs-danger)}.hs-list-footer{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:4px 8px 6px}.hs-summary{display:flex;gap:8px;align-items:center;min-height:24px;padding:8px 10px;border:1px solid var(--hs-border);border-radius:8px;background:var(--hs-surface);font-size:13px}.hs-dot{width:8px;height:8px;border-radius:999px;background:var(--hs-primary);flex:0 0 auto}:host>div:empty,:host>div:has(>[data-lazy-state]){min-height:190px}", n = { props: { type: "object", properties: { config: { type: "object", default: {}, description: "Current source/sink config containing connection_id and object_type." } } } }, a = {
  wippy: n
};
class e extends r {
  static get wippyConfig() {
    return {
      propsSchema: a.wippy.props,
      hostCssKeys: ["themeConfigUrl", "primeVueCssUrl"],
      inlineCss: p
    };
  }
  static get vueConfig() {
    return o(() => import("./HubSpotPicker-B2v-qPD3.js").then((t) => ({ rootComponent: t.default, plugins: [i] })), { surface: "compact", loading: "Loading HubSpot picker…", failed: "Could not load the HubSpot picker. Reload the page to try again.", delay: 200, timeout: 3e4 });
  }
}
async function h() {
  return e;
}
s(import.meta.url, e);
export {
  h as webComponent
};
//# sourceMappingURL=picker.js.map
