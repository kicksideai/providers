// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { WippyVueElement, define, lazyVueConfig } from '@wippy-fe/webcomponent-vue'
import type { WippyElementConfig, WippyPropsSchema } from '@wippy-fe/webcomponent-vue'
import { PrimeVuePlugin } from '@wippy-fe/theme/primevue-plugin'
import stylesText from './styles.css?inline'
import pkg from '../package.json'

interface Props {
  config?: { namespace?: string } | null
}

class KicksideSalesforceSetupElement extends WippyVueElement<Props> {
  static get wippyConfig(): WippyElementConfig<Props> {
    return {
      propsSchema: pkg.wippy.props as WippyPropsSchema,
      hostCssKeys: ['themeConfigUrl', 'primeVueCssUrl'] as const,
      inlineCss: stylesText,
    }
  }

  static get vueConfig() {
    return lazyVueConfig(() => import('./app/SalesforceSetup.vue').then(module => ({ rootComponent: module.default, plugins: [PrimeVuePlugin] })), { surface: 'compact', loading: 'Loading the Salesforce setup…', failed: 'Could not load the Salesforce setup. Reload the page to try again.', delay: 200, timeout: 30000 })
  }
}

export async function webComponent() {
  return KicksideSalesforceSetupElement
}

define(import.meta.url, KicksideSalesforceSetupElement)
