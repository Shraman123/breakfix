"""Parsers against captured-style output: no root, no network."""
import unittest

from triage import host, kube, network, vpn


class Host(unittest.TestCase):
    def test_df(self):
        text = "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/loop0 100 5 95 5% /mnt/a b\n"
        self.assertEqual(host.parse_df(text), {"/mnt/a b": 5})

    def test_nofile(self):
        self.assertEqual(host.parse_nofile("Max open files            64                   64   files\n"), 64)
        self.assertIsNone(host.parse_nofile("Max open files            unlimited  unlimited files\n"))


class Network(unittest.TestCase):
    def test_ping(self):
        self.assertEqual(network.classify_ping(0, ""), "ok")
        self.assertEqual(network.classify_ping(1, "From 10.0.1.1 Frag needed and DF set (mtu = 1400)"), "told")
        self.assertEqual(network.classify_ping(1, "100% packet loss"), "lost")

    def test_mtu_search(self):
        for real in (576, 1280, 1400, 1499):
            self.assertEqual(network.find_mtu(lambda s: "ok" if s <= real else "lost"), real)

    def test_tls(self):
        self.assertEqual(network.classify_tls(21, 1)[0], "tls-missing-intermediate")
        self.assertEqual(network.classify_tls(20, 2)[0], "tls-untrusted-ca")
        self.assertEqual(network.classify_tls(10, 2)[0], "tls-expired")
        self.assertEqual(network.classify_tls(62, 2)[0], "tls-name-mismatch")

    def test_ospf(self):
        stuck = {"neighbors": {"2.2.2.2": [{"nbrState": "ExStart/-", "ifaceName": "wan:10.0.2.1"}]}}
        full = {"neighbors": {"2.2.2.2": [{"nbrState": "Full/-"}]}}
        self.assertEqual([f.code for f in network.analyse_ospf("r1", stuck)], ["ospf-mtu-mismatch"])
        self.assertEqual(network.analyse_ospf("r1", full), [])

    def test_bgp(self):
        def code(**n):
            return [f.code for f in network.analyse_bgp("r1", {"10.0.2.2": n})]
        self.assertEqual(code(bgpState="Established"), [])
        self.assertEqual(code(bgpState="Idle", lastNotificationReason="OPEN Message Error/Bad Peer AS"), ["bgp-wrong-as"])
        self.assertEqual(code(bgpState="Active"), ["bgp-down"])

    def test_nat(self):
        line = "tcp 6 110 SYN_SENT src=10.0.1.2 dst=203.0.113.10 sport=5 dport=80 [UNREPLIED] src=203.0.113.10 dst={} sport=80 dport=5"
        self.assertEqual([f.code for f in network.analyse_nat("r1", line.format("10.0.1.2"))], ["nat-missing-snat"])
        self.assertEqual(network.analyse_nat("r1", line.format("203.0.113.1")), [])  # translated, server just silent

    def test_haproxy(self):
        head = "# pxname,svname,status,check_status,check_code\n"
        def code(*rows):
            return [f.code for f in network.analyse_haproxy(head + "\n".join(rows))]
        self.assertEqual(code("app,a,DOWN,L7STS,404", "app,b,DOWN,L7STS,404", "app,BACKEND,DOWN,,"), ["lb-health-check-mismatch"])
        self.assertEqual(code("app,a,DOWN,L4CON,", "app,b,DOWN,L4CON,"), ["lb-backends-down"])
        self.assertEqual(code("app,a,UP,L7OK,200", "app,b,DOWN,L4CON,"), [])


class Vpn(unittest.TestCase):
    def test_ipsec(self):
        def code(status, log):
            return [f.code for f in vpn.analyse_ipsec("gw", status, log)]
        self.assertEqual(code("ESTABLISHED .. INSTALLED", "old NO_PROPOSAL_CHOSEN"), [])
        self.assertEqual(code("", "received NO_PROPOSAL_CHOSEN notify"), ["ipsec-proposal-mismatch"])
        self.assertEqual(code("", "received AUTHENTICATION_FAILED notify"), ["ipsec-auth-failed"])
        self.assertEqual(code("", ""), ["ipsec-down"])


class Kube(unittest.TestCase):
    pod = {"metadata": {"name": "web-1", "labels": {"app": "web"}}, "spec": {"containers": []}}

    def policy(self, egress):
        return {"metadata": {"name": "p"}, "spec": {"podSelector": {}, "policyTypes": ["Egress"], "egress": egress}}

    def test_selector(self):
        svc = lambda v: {"metadata": {"name": "s"}, "spec": {"selector": {"app": v}}}
        self.assertEqual(kube.analyse_services([svc("web")], [self.pod]), [])
        self.assertEqual(kube.analyse_services([svc("web-v2")], [self.pod])[0].code, "service-selector-mismatch")

    def test_policy(self):
        blocked = kube.analyse_policies([self.policy([{"ports": [{"port": 443}]}])], [self.pod])
        self.assertEqual([f.code for f in blocked], ["netpol-blocks-dns"])
        self.assertEqual(kube.analyse_policies([self.policy([{"ports": [{"port": 53}]}])], [self.pod]), [])
        # policies are additive: a second one that allows DNS is enough
        both = [self.policy([{"ports": [{"port": 443}]}]), self.policy([{"ports": [{"port": 53}]}])]
        self.assertEqual(kube.analyse_policies(both, [self.pod]), [])

    def test_oom(self):
        pod = {"metadata": {"name": "api"}, "spec": {"containers": [{"name": "c", "resources": {"limits": {"memory": "64Mi"}}}]},
               "status": {"containerStatuses": [{"name": "c", "ready": False, "restartCount": 3, "state": {"waiting": {"reason": "CrashLoopBackOff"}},
                                                 "lastState": {"terminated": {"reason": "OOMKilled", "exitCode": 137}}}]}}
        found = kube.analyse_pods([pod])
        self.assertEqual(found[0].code, "oom-killed")
        self.assertIn("64Mi", found[0].evidence)


if __name__ == "__main__":
    unittest.main()
