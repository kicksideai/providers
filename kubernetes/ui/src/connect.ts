// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { WippyVueElement, define, lazyVueConfig } from '@wippy-fe/webcomponent-vue'
import type { WippyElementConfig, WippyPropsSchema } from '@wippy-fe/webcomponent-vue'
import type { ConnectProps, ConnectEvents } from './types'

import css from './styles.css?inline'
import pkg from '../package.json'

class KubernetesConnectElement extends WippyVueElement<ConnectProps, ConnectEvents> {
  static get wippyConfig(): WippyElementConfig<ConnectProps> {
    return {
      propsSchema: pkg.wippy.props as WippyPropsSchema,
      hostCssKeys: ['themeConfigUrl'],
      inlineCss: css,
    }
  }

  static get vueConfig() {
    return lazyVueConfig(
      () => import('./app/Connect.vue').then(module => ({ rootComponent: module.default })),
      {
        surface: 'compact',
        loading: 'Loading the Kubernetes connection editor…',
        failed: 'Could not load the Kubernetes connection editor. Reload the page to try again.',
        delay: 200,
        timeout: 30000,
      },
    )
  }
}

export async function webComponent() {
  return KubernetesConnectElement
}

define(import.meta.url, KubernetesConnectElement)
