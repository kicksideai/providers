-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside.proxmox.client:url_guard:
-- HTTPS base URL validation, private LAN + cloud metadata SSRF blocking (IPv4,
-- canonical RFC 4291 8-hextet IPv6, NAT64, non-canonical numeric IPv4, trailing
-- dots), token/node/vmid/storage/snapshot/UPID validators, allowlists, governed
-- dynamic API v2 denylists, and secret/5xx redaction.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("proxmox url_guard", function()
        test.it("accepts valid self-hosted LAN and FQDN HTTPS base URLs", function()
            local u1, e1 = url_guard.validate_base_url("https://pve1.lan:8006")
            test.is_nil(e1)
            test.eq(u1, "https://pve1.lan:8006")

            local u2, e2 = url_guard.validate_base_url("https://192.168.10.20:8006/")
            test.is_nil(e2)
            test.eq(u2, "https://192.168.10.20:8006")

            local u3, e3 = url_guard.validate_base_url("https://10.0.0.5:8006")
            test.is_nil(e3)
            test.eq(u3, "https://10.0.0.5:8006")

            local u4, e4 = url_guard.validate_base_url("https://[fd12:3456:789a::10]:8006")
            test.is_nil(e4)
            test.eq(u4, "https://[fd12:3456:789a::10]:8006")

            local u5, e5 = url_guard.validate_base_url("https://proxmox.example.com")
            test.is_nil(e5)
            test.eq(u5, "https://proxmox.example.com")
        end)

        test.it("rejects plain HTTP, paths, userinfo, query, fragment, percent-encoding, and trailing dots", function()
            local bad_urls = {
                "",
                "http://pve1.lan:8006",
                "http://192.168.1.10:8006",
                "ftp://pve1.lan:8006",
                "https://user:pass@pve1.lan:8006",
                "https://pve1.lan:8006/api2/json",
                "https://pve1.lan:8006/extra",
                "https://pve1.lan:8006?foo=bar",
                "https://pve1.lan:8006#frag",
                "https://pve1.lan:8006%2f",
                "https://pve1.lan.:8006",
                "https://pve1.lan:99999",
                "https://pve1.lan:0",
                "https://pve1..lan:8006",
                "https://pve1.lan:abc",
                "https://[::1]8006",
                "https://[::1]:",
                "https://[fd12:3456::1]8006",
                "https://[fd12:3456::1]:",
            }
            for _, raw in ipairs(bad_urls) do
                local ok, err = url_guard.validate_base_url(raw)
                test.is_nil(ok, "should reject: " .. raw)
                test.not_nil(err, "should return error for: " .. raw)
            end
            test.is_nil(url_guard.origin_of("https://[::1]8006/api2/json"))
            test.is_nil(url_guard.origin_of("https://[::1]:/api2/json"))
        end)

        test.it("blocks IPv4, hostname, trailing-dot, non-canonical numeric, IPv6, and NAT64 cloud metadata endpoints", function()
            local blocked = {
                "https://169.254.169.254:8006",
                "https://169.254.0.1",
                "https://100.100.100.200:8006",
                "https://0.0.0.0:8006",
                "https://metadata.google.internal",
                "https://metadata.google.internal.",
                "https://metadata.azure.internal:8006",
                "https://metadata.goog",
                "https://instance-data",
                "https://2852039166:8006",
                "https://0xa9fea9fe:8006",
                "https://0251.0376.0251.0376:8006",
                "https://169.254.43518:8006",
                "https://169.254.169.0254:8006",
                "https://[::]:8006",
                "https://[fe80::1]:8006",
                "https://[febf::1234]:8006",
                "https://[fd00:ec2::254]:8006",
                "https://[FD00:0EC2:0:0:0:0:0:0254]:8006",
                "https://[::ffff:169.254.169.254]:8006",
                "https://[::ffff:a9fe:a9fe]:8006",
                "https://[::ffff:100.100.100.200]:8006",
                "https://[::ffff:6464:64c8]:8006",
                "https://[::169.254.169.254]:8006",
                "https://[::a9fe:a9fe]:8006",
                "https://[::ffff:0:169.254.169.254]:8006",
                "https://[64:ff9b::169.254.169.254]:8006",
                "https://[64:ff9b::100.100.100.200]:8006",
                "https://[64:ff9b:1::1]:8006",
                "https://[0:0:0:0:0:ffff:a9fe:a9fe]:8006",
            }
            for _, raw in ipairs(blocked) do
                local ok, err = url_guard.validate_base_url(raw)
                test.is_nil(ok, "metadata/blocked URL must be rejected: " .. raw)
                test.not_nil(err, "expected error for: " .. raw)
            end
        end)

        test.it("canonicalizes origins including IPv6 expansion and default HTTPS port", function()
            test.eq(url_guard.origin_of("https://pve1.lan/api2/json/version"), "https://pve1.lan:443")
            test.eq(url_guard.origin_of("https://PVE1.LAN:443/api2/json"), "https://pve1.lan:443")
            test.eq(url_guard.origin_of("https://pve1.lan:8006/api2/json"), "https://pve1.lan:8006")
            test.eq(
                url_guard.origin_of("https://[fd12:3456::1]:8006/api2/json"),
                url_guard.origin_of("https://[FD12:3456:0:0:0:0:0:0001]:8006/other")
            )
            test.is_nil(url_guard.origin_of("https://user@pve1.lan:8006/"))
        end)

        test.it("validates token_id, ca_cert_pem, node, guest_type, vmid, storage, snapshot, and UPID", function()
            local tid, te = url_guard.validate_token_id("kickside@pve!automation")
            test.is_nil(te)
            test.eq(tid, "kickside@pve!automation")
            test.is_nil(url_guard.validate_token_id("invalid-no-realm"))
            test.is_nil(url_guard.validate_token_id("user@pve!bad=secret"))
            test.is_nil(url_guard.validate_token_id("user@pve!bad token"))

            local pem = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----"
            local ok_pem, pem_err = url_guard.validate_ca_cert_pem(pem)
            test.is_nil(pem_err)
            test.eq(ok_pem, pem)
            local _, key_err = url_guard.validate_ca_cert_pem("-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----")
            test.not_nil(key_err)
            local _, bad_pem = url_guard.validate_ca_cert_pem("not-a-cert")
            test.not_nil(bad_pem)

            test.eq(url_guard.validate_node_name("pve1"), "pve1")
            test.eq(url_guard.validate_node_name("pve-node-01"), "pve-node-01")
            test.is_nil(url_guard.validate_node_name("../other"))
            test.is_nil(url_guard.validate_node_name("-bad"))

            test.eq(url_guard.validate_guest_type("QEMU"), "qemu")
            test.eq(url_guard.validate_guest_type("lxc"), "lxc")
            test.is_nil(url_guard.validate_guest_type("docker"))

            test.eq(url_guard.validate_vmid(100), 100)
            test.eq(url_guard.validate_vmid("250"), 250)
            test.is_nil(url_guard.validate_vmid(99))
            test.is_nil(url_guard.validate_vmid(100.5))
            test.is_nil(url_guard.validate_vmid("0100"))

            test.eq(url_guard.validate_storage_id("local-lvm"), "local-lvm")
            test.is_nil(url_guard.validate_storage_id("../etc"))

            test.eq(url_guard.validate_snapshot_name("pre_upgrade-1"), "pre_upgrade-1")
            test.is_nil(url_guard.validate_snapshot_name("current"))
            test.is_nil(url_guard.validate_snapshot_name("123bad"))

            local upid = "UPID:pve1:00001234:000ABCDE:65F00000:qmstart:100:kickside@pve!automation:"
            local u_ok, u_node, u_id, u_err = url_guard.validate_upid(upid)
            test.is_nil(u_err)
            test.eq(u_ok, upid)
            test.eq(u_node, "pve1")
            test.eq(u_id, "100")
            test.is_nil(url_guard.validate_upid("UPID:../evil:1:2:3:t:1:u:"))
        end)

        test.it("parses allowed_nodes and allowed_vmids ranges accurately", function()
            local nodes, n_err = url_guard.parse_allowed_nodes("pve1, pve2")
            test.is_nil(n_err)
            test.eq(nodes.count, 2)
            test.is_true(nodes.set["pve1"])
            test.is_true(nodes.set["pve2"])

            local vmids, v_err = url_guard.parse_allowed_vmids("100, 105, 200-205")
            test.is_nil(v_err)
            test.is_true(vmids.allows(100))
            test.is_true(vmids.allows(105))
            test.is_true(vmids.allows(200))
            test.is_true(vmids.allows(203))
            test.is_true(vmids.allows(205))
            test.is_false(vmids.allows(101))
            test.is_false(vmids.allows(199))
            test.is_false(vmids.allows(206))

            local _, inv_err = url_guard.parse_allowed_vmids("250-200")
            test.not_nil(inv_err)
        end)

        test.it("enforces default-deny dynamic API v2 allowlists for reads and mutations", function()
            local ok_r, r_err = url_guard.validate_api_path("/api2/json/nodes/pve1/qemu/100/rrddata", false)
            test.is_nil(r_err)
            test.eq(ok_r.path, "/nodes/pve1/qemu/100/rrddata")
            test.eq(ok_r.node, "pve1")
            test.eq(ok_r.guest_type, "qemu")
            test.eq(ok_r.vmid, 100)

            -- Verify representative allowed read routes
            for _, p in ipairs({
                "/version",
                "/cluster/status",
                "/cluster/resources",
                "/cluster/nextid",
                "/cluster/backup/job-1",
                "/cluster/ha/resources/vm:100",
                "/cluster/ha/status/current",
                "/cluster/replication/100-0",
                "/pools/prod",
                "/nodes/pve1/disks/list",
                "/nodes/pve1/network/vmbr0",
                "/nodes/pve1/qemu/100/pending",
                "/nodes/pve1/qemu/100/snapshot/snap1/config",
                "/nodes/pve1/qemu/100/firewall/rules/0",
                "/nodes/pve1/lxc/205/interfaces",
            }) do
                local res, err = url_guard.validate_api_path(p, false)
                test.is_nil(err, "read path must be allowed: " .. p)
                test.not_nil(res)
            end

            local read_blocked = {
                "/access/ticket",
                "/access/tfa",
                "/access/password",
                "/access/openid/auth-url",
                "/access/domains",
                "/access/users",
                "/access/users/kickside@pve/token/automation",
                "/cluster/config/join",
                "/cluster/acme/account/default",
                "/cluster/ha/status/manager_status",
                "/cluster/notifications/endpoints",
                "/nodes/pve1/certificates/info",
                "/nodes/pve1/query-url-metadata",
                "/nodes/pve1/syslog",
                "/nodes/pve1/journal",
                "/nodes/pve1/report",
                "/nodes/pve1/scan/nfs",
                "/nodes/pve1/vncshell",
                "/nodes/pve1/termproxy",
                "/nodes/pve1/execute",
                "/nodes/pve1/replication/100-0/log",
                "/nodes/pve1/qemu/100/vncproxy",
                "/nodes/pve1/qemu/100/monitor",
                "/nodes/pve1/qemu/100/sendkey",
                "/nodes/pve1/qemu/100/remote_migrate",
                "/nodes/pve1/lxc/205/remote_migrate",
                "/nodes/pve1/qemu/100/cloudinit/dump",
                "/nodes/pve1/qemu/100/agent/exec",
                "/nodes/pve1/qemu/100/agent/network-get-interfaces",
                "/nodes/pve1/qemu/100/agent/file-read",
                "/nodes/pve1/qemu/100/agent/set-user-password",
                "/nodes/pve1/storage/local/download-url",
                "/nodes/pve1/storage/local/import-metadata",
                "/nodes/pve1/storage/local/file-restore/download",
                "/nodes/pve1/storage/local/file-restore/list",
                "/nodes/pve1/vzdump/extractconfig",
                "/nodes/pve1/../pve2/status",
                "/nodes/pve1/status?foo=bar",
                "/nodes/pve1/future-pve9-endpoint",
                "/unknown/root",
            }
            for _, p in ipairs(read_blocked) do
                local res, err = url_guard.validate_api_path(p, false)
                test.is_nil(res, "read path must be blocked: " .. p)
                test.not_nil(err, "expected error for read path: " .. p)
            end

            local write_ok, w_err = url_guard.validate_api_path("/nodes/pve1/qemu/100/config", true)
            test.is_nil(w_err)
            test.eq(write_ok.node, "pve1")
            test.eq(write_ok.vmid, 100)
            test.eq(write_ok.subresource, "config")

            local write_blocked = {
                "/access/users",
                "/access/acl",
                "/access/roles",
                "/cluster/config/nodes",
                "/cluster/ha/resources",
                "/cluster/firewall/options",
                "/cluster/backup",
                "/cluster/notifications/endpoints",
                "/cluster/metrics/server",
                "/cluster/replication",
                "/cluster/mapping/dir",
                "/cluster/mapping/pci",
                "/storage/local",
                "/nodes/pve1/storage/local/download-url",
                "/nodes/pve1/storage/local/oci-registry-pull",
                "/nodes/pve1/storage/local/file-restore/download",
                "/nodes/pve1/storage/local/upload",
                "/nodes/pve1/qemu/100",
                "/nodes/pve1/future-pve9-mutate",
                "/nodes/pve1/vzdump",
                "/nodes/pve1/vzdump/extractconfig",
                "/nodes/pve1/firewall/options",
                "/nodes/pve1/ceph/osd",
                "/nodes/pve1/sdn/zones",
                "/nodes/pve1/replication",
                "/nodes/pve1/certificates/custom",
                "/nodes/pve1/execute",
                "/nodes/pve1/apt/update",
                "/nodes/pve1/services/pvedaemon/restart",
                "/nodes/pve1/status",
                "/nodes/pve1/network",
                "/nodes/pve1/stopall",
                "/nodes/pve1/qemu/100/monitor",
                "/nodes/pve1/qemu/100/sendkey",
                "/nodes/pve1/qemu/100/remote_migrate",
                "/nodes/pve1/lxc/205/remote_migrate",
                "/nodes/pve1/qemu/100/cloudinit/dump",
                "/nodes/pve1/qemu/100/agent/file-write",
                "/nodes/pve1/qemu/100/agent/shutdown",
            }
            for _, p in ipairs(write_blocked) do
                local res, err = url_guard.validate_api_path(p, true)
                test.is_nil(res, "write path must be blocked: " .. p)
                test.not_nil(err, "expected error for write path: " .. p)
            end

            -- Guest config host-escape / passthrough key guard (including cicustom)
            test.is_nil(url_guard.validate_guest_config_body({ description = "safe", cores = 4, tags = "web" }))
            for _, bad_body in ipairs({
                { hookscript = "local:snippets/evil.sh" },
                { args = "-drive file=/etc/shadow" },
                { cicustom = "user=local:snippets/ci.yaml" },
                { ["lxc.hook.pre-start"] = "/bin/sh" },
                { mp0 = "/etc,mp=/mnt/host" },
                { hostpci0 = "0000:01:00.0" },
                { usb0 = "host=1-1" },
                { serial0 = "/dev/ttyS0" },
                { parallel0 = "/dev/parport0" },
                { dev0 = "/dev/kvm" },
                { virtiofs0 = "dirid=host-etc" },
                { delete = "description,hookscript" },
            }) do
                local g_err = url_guard.validate_guest_config_body(bad_body)
                test.not_nil(g_err)
                test.is_true(errors.is(g_err, errors.PERMISSION_DENIED))
            end

            -- Multi-VMID volume extractor across all Proxmox volume formats (including directory storage)
            test.eq(#url_guard.extract_volume_vmids("local-lvm:vm-100-disk-0"), 1)
            test.eq(url_guard.extract_volume_vmids("local-lvm:base-999-disk-0")[1], 999)
            test.eq(url_guard.extract_volume_vmids("local-zfs:basevol-998-disk-0")[1], 998)
            test.eq(url_guard.extract_volume_vmids("local:backup/vzdump-qemu-997.vma.zst")[1], 997)
            test.eq(url_guard.extract_volume_vmids("local:backup/vzdump-qemu-999_copy.vma.zst")[1], 999)
            test.eq(url_guard.extract_volume_vmids("local:backup/vzdump-lxc-996.tar.zst")[1], 996)
            test.eq(url_guard.extract_volume_vmids("local:999/custom.qcow2")[1], 999)
            local dir_multi = url_guard.extract_volume_vmids("local:999/vm-100-disk-0.qcow2")
            test.eq(#dir_multi, 2)
            test.eq(url_guard.extract_volume_vmids("/images/995/custom.qcow2")[1], 995)
            test.eq(url_guard.extract_volume_vmids("local:images/999/custom.qcow2")[1], 999)
            test.eq(#url_guard.extract_volume_vmids("local:images/999/vm-100-disk-0.qcow2"), 2)
            test.eq(#url_guard.extract_volume_vmids("images/999/vm-100-disk-0.qcow2"), 2)
            test.eq(url_guard.extract_volume_vmids("local-lvm:0,import-from=local:images/999/custom.qcow2")[1], 999)
            test.eq(url_guard.extract_volume_vmids("pbs:backup/vm/100/2025-01-01T00:00:00Z")[1], 100)
            test.eq(url_guard.extract_volume_vmids("pbs:backup/vm/999/2025-01-01T00:00:00Z")[1], 999)
            test.eq(url_guard.extract_volume_vmids("pbs:backup/ct/998/2025-01-01T00:00:00Z")[1], 998)
            local multi = url_guard.extract_volume_vmids("vzdump-qemu-100-x/vzdump-qemu-999-y.vma.zst")
            test.eq(#multi, 2)
            test.eq(multi[1], 100)
            test.eq(multi[2], 999)

            -- Disk/volume host-path, percent-encoding, and cross-VM import-from guard
            local allow_100 = function(id) return id == 100 end
            test.is_nil(url_guard.validate_guest_disk_params({ scsi0 = "local-lvm:vm-100-disk-0,size=32G" }, allow_100))
            for _, bad_disk in ipairs({
                { scsi1 = "/dev/sda" },
                { scsi1 = "local:100/disk%2e%2e.qcow2" },
                { virtio0 = "local-lvm:0,import-from=/etc/shadow" },
                { ide0 = "file=/host/disk.raw" },
                { scsi1 = "volume=/dev/sda" },
                { scsi1 = "size=1G,volume=/dev/sda" },
                { rootfs = "rootfs_placeholder,volume=/etc/shadow" },
                { ide0 = "media=cdrom file=/dev/sda" },
                { scsi1 = "size=1G,/dev/sda" },
                { cdrom = "/dev/sda" },
                { cdrom = "size=1G,volume=/dev/sda" },
                { cdrom = "local-lvm:vm-999-disk-0" },
                { scsi1 = "local-lvm:vm-999-disk-0" },
                { scsi1 = "local-lvm:base-999-disk-0" },
                { scsi1 = "local:999/custom.qcow2" },
                { scsi1 = "local:999/vm-100-disk-0.qcow2" },
                { scsi1 = "local:images/999/vm-100-disk-0.qcow2" },
                { scsi1 = "local-lvm:0,import-from=local-lvm:vm-999-disk-0" },
                { scsi1 = "local-lvm:0,import-from=local:999/custom.qcow2" },
                { scsi1 = "local-lvm:0,import-from=local:images/999/custom.qcow2" },
                { rootfs = "local-zfs:subvol-999-disk-0" },
            }) do
                local d_err = url_guard.validate_guest_disk_params(bad_disk, allow_100)
                test.not_nil(d_err)
                test.is_true(errors.is(d_err, errors.PERMISSION_DENIED))
            end
        end)

        test.it("redacts PVEAPIToken, sensitive config keys, private keys, and 5xx bodies", function()
            local raw = "error with PVEAPIToken=kickside@pve!auto=test-secret-alpha-0001 and Authorization: Bearer test-bearer-val-999 and PVEAuthCookie=cookie-val-123 via http://proxyuser:proxypass@proxy.lan:3128"
            local red = url_guard.redact(raw, { "test-secret-alpha-0001" })
            test.is_nil(red:find("test-secret-alpha-0001", 1, true))
            test.is_nil(red:find("test-bearer-val-999", 1, true))
            test.is_nil(red:find("cookie-val-123", 1, true))
            test.is_nil(red:find("proxypass", 1, true))
            test.not_nil(red:find("://[REDACTED]@proxy.lan:3128", 1, true))
            test.not_nil(red:find("PVEAPIToken=[REDACTED]", 1, true))
            test.not_nil(red:find("Authorization: [REDACTED]", 1, true))

            local msg, det = url_guard.redact_5xx_error(502)
            test.eq(msg, "Proxmox VE API server error (HTTP 502)")
            test.eq(det, "Upstream 5xx response body redacted")

            local sanitized = url_guard.redact_table({
                name = "web-01",
                cipassword = "test-cloudinit-pass",
                ["ssh-public-keys"] = "ssh-rsa AAAAB3",
                http_proxy = "http://u:p@proxy.lan:3128",
                nested = {
                    ["encryption-key"] = "test-enc-key",
                    note = "contains test-secret-alpha-0001 inline",
                },
            }, { "test-secret-alpha-0001" })
            test.eq(sanitized.name, "web-01")
            test.eq(sanitized.cipassword, "[REDACTED]")
            test.eq(sanitized["ssh-public-keys"], "[REDACTED]")
            test.eq(sanitized.http_proxy, "[REDACTED]")
            test.eq(sanitized.nested["encryption-key"], "[REDACTED]")
            test.is_nil(sanitized.nested.note:find("test-secret-alpha-0001", 1, true))

            -- Proxmox /pending rows ({ key, value, pending }) must preserve key and redact value & pending for sensitive keys
            local pending_redacted = url_guard.redact_table({
                { key = "cipassword", value = "test-pending-val-1", pending = "test-pending-val-2" },
                { key = "sshkeys", value = "ssh-rsa AAAA", pending = "ssh-ed25519 BBBB" },
                { key = "cores", value = 2, pending = 4 },
            }, {})
            test.eq(pending_redacted[1].key, "cipassword")
            test.eq(pending_redacted[1].value, "[REDACTED]")
            test.eq(pending_redacted[1].pending, "[REDACTED]")
            test.eq(pending_redacted[2].key, "sshkeys")
            test.eq(pending_redacted[2].value, "[REDACTED]")
            test.eq(pending_redacted[2].pending, "[REDACTED]")
            test.eq(pending_redacted[3].key, "cores")
            test.eq(pending_redacted[3].value, 2)
            test.eq(pending_redacted[3].pending, 4)
        end)
    end)
end

return test.run_cases(define_tests)
