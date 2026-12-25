// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import { parseKubeconfig } from './kubeconfig'

const SAMPLE_KUBECONFIG_YAML = `
apiVersion: v1
kind: Config
current-context: prod-k3s
clusters:
  - name: prod-cluster
    cluster:
      server: https://10.20.0.10:6443/
      certificate-authority-data: LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tClRFU1QKLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQ==
  - name: dev-cluster
    cluster:
      server: https://127.0.0.1:6444
      insecure-skip-tls-verify: true
contexts:
  - name: prod-k3s
    context:
      cluster: prod-cluster
      user: prod-sa
      namespace: payments
  - name: dev-kind
    context:
      cluster: dev-cluster
      user: dev-cert
users:
  - name: prod-sa
    user:
      token: sa-sample-token-123
  - name: dev-cert
    user:
      client-certificate-data: ZmFrZQ==
      client-key-data: ZmFrZQ==
`

describe('parseKubeconfig', () => {
  it('parses multi-context YAML kubeconfig with CA data, namespace, and bearer token', () => {
    const res = parseKubeconfig(SAMPLE_KUBECONFIG_YAML)
    expect(res.ok).toBe(true)
    expect(res.currentContext).toBe('prod-k3s')
    expect(res.contexts).toHaveLength(2)

    const prod = res.contexts[0]
    expect(prod.apiUrl).toBe('https://10.20.0.10:6443')
    expect(prod.namespace).toBe('payments')
    expect(prod.token).toBe('sa-sample-token-123')
    expect(prod.ca).toContain('BEGIN CERTIFICATE')
    expect(prod.insecureSkipVerify).toBe(false)
    expect(prod.warning).toBeUndefined()

    const dev = res.contexts[1]
    expect(dev.insecureSkipVerify).toBe(true)
    expect(dev.unsupportedAuth).toBe('client-cert')
    expect(dev.warning).toContain('Client-certificate')
  })

  it('parses JSON kubeconfig documents', () => {
    const jsonDoc = JSON.stringify({
      'current-context': 'gke-main',
      clusters: [{ name: 'gke', cluster: { server: 'https://34.10.20.30' } }],
      contexts: [{ name: 'gke-main', context: { cluster: 'gke', user: 'bot', namespace: 'apps' } }],
      users: [{ name: 'bot', user: { token: 'json-tok-abc' } }],
    })
    const res = parseKubeconfig(jsonDoc)
    expect(res.ok).toBe(true)
    expect(res.contexts[0].apiUrl).toBe('https://34.10.20.30')
    expect(res.contexts[0].token).toBe('json-tok-abc')
    expect(res.contexts[0].namespace).toBe('apps')
  })

  it('warns cleanly when context uses exec auth plugin', () => {
    const yaml = `
apiVersion: v1
kind: Config
clusters:
  - name: eks
    cluster:
      server: https://eks.example.com
contexts:
  - name: eks
    context:
      cluster: eks
      user: aws-exec
users:
  - name: aws-exec
    user:
      exec:
        apiVersion: client.authentication.k8s.io/v1beta1
        command: aws
`
    const res = parseKubeconfig(yaml)
    expect(res.ok).toBe(true)
    expect(res.contexts[0].unsupportedAuth).toBe('exec')
    expect(res.contexts[0].warning).toContain('exec auth plugin')
  })

  it('returns clear error for empty or clusterless input', () => {
    expect(parseKubeconfig('').ok).toBe(false)
    expect(parseKubeconfig('apiVersion: v1\nkind: Pod').ok).toBe(false)
  })
})
