import { on } from '@wippy-fe/proxy'
import {
  componentEvent,
  componentMetaEvent,
  type ComponentDeletionEvent,
  type ComponentMetaEvent,
} from '@kickside/ui-kit/componentRealtime'

export { componentMetaEvent, type ComponentDeletionEvent, type ComponentMetaEvent }

export function subscribeComponentMeta(
  componentId: string,
  cb: (event: ComponentMetaEvent) => void,
  onDeletion?: (event: ComponentDeletionEvent) => void,
): (() => void) | null {
  if (!componentId) return null
  const off = on(`component.${componentId}`, (msg: unknown) => {
    const event = componentEvent(msg, componentId)
    if (!event) return
    if (event.event === 'component.meta.changed') cb(event)
    else onDeletion?.(event)
  })
  return typeof off === 'function' ? off : null
}
