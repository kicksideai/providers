// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { WippyVueElement, define, lazyVueConfig } from '@wippy-fe/webcomponent-vue'
import type { WippyElementConfig, WippyPropsSchema } from '@wippy-fe/webcomponent-vue'
import type { ComponentEvents, ComponentProps } from './types.ts'
import stylesText from './styles.css?inline'
import pkg from '../package.json'

class KickSideBrowserElement extends WippyVueElement<ComponentProps, ComponentEvents> {
  static get wippyConfig(): WippyElementConfig<ComponentProps> {
    return {
      propsSchema: pkg.wippy.props as WippyPropsSchema,
      hostCssKeys: ['themeConfigUrl', 'primeVueCssUrl', 'iframeCssUrl'] as const,
      inlineCss: stylesText,
    }
  }

  static get vueConfig() {
    return lazyVueConfig(
      () => import('./lazy-mount.ts').then((module) => module.mountConfig),
      { surface: 'page', loading: 'Loading…', failed: 'Could not load this page. Reload the page to try again.', timeout: 30000 },
    )
  }
}

export async function webComponent() {
  return KickSideBrowserElement
}

define(import.meta.url, KickSideBrowserElement)
