#!/usr/bin/python3
"""Prepares Active Directory for automatic certificate enrollment.

Created by the Webmin module ca-server. Run it as root on one Samba domain
controller; the changes are replicated to the others. It

  1. creates the service account of the enrollment service with the
     Kerberos name HTTP/<host> and exports its key into a keytab file,
  2. publishes the CA certificate in the directory (Certification
     Authorities, AIA, Enrollment Services), so that domain members trust it,
  3. creates the group policy "<CA> - Autoenrollment", which switches
     automatic enrollment on and names the enrollment server.

Running it again updates what is there. --remove takes everything away.
"""
import argparse
import base64
import getpass
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import tempfile

sys.stdout.reconfigure(line_buffering=True)

# Filled in by the module
CONFIG = json.loads(base64.b64decode("@CONFIG@"))

MARK = "Webmin CA enrollment service"
AE = "Software\\Policies\\Microsoft\\Cryptography\\AutoEnrollment"
PS = "Software\\Policies\\Microsoft\\Cryptography\\PolicyServers"


def fail(msg):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


try:
    import ldb
    from samba.auth import system_session
    from samba.dcerpc import misc
    from samba.ndr import ndr_unpack
    from samba.param import LoadParm
    from samba.samdb import SamDB
except ImportError:
    fail("The Samba Python modules are missing; run this on a Samba domain controller")


def tool(*args, env=None):
    r = subprocess.run(("samba-tool",) + args, env=env, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if r.returncode:
        fail("samba-tool %s:\n%s" % (" ".join(args[:3]), r.stdout))
    return r.stdout


class Setup:
    def __init__(self, opts):
        self.o = opts
        lp = LoadParm()
        lp.load_default()
        if "domain controller" not in lp.get("server role"):
            fail("This server is not a Samba domain controller")
        self.sam = SamDB(url=lp.samdb_url(), session_info=system_session(), lp=lp)
        self.base = str(self.sam.get_default_basedn())
        self.pks = "CN=Public Key Services,CN=Services," + str(self.sam.get_config_basedn())
        self.realm = lp.get("realm").upper()
        if self.realm != CONFIG["realm"]:
            fail("This is realm %s, but the module is set up for %s" % (self.realm, CONFIG["realm"]))
        self.der = base64.b64decode(CONFIG["ca_cert"])
        self.gpo_name = CONFIG["ca_name"] + " - Autoenrollment"
        self.ccache = None

    # -- service account ------------------------------------------------

    def find(self, flt, attrs=(), base=None):
        return list(self.sam.search(base or self.base, ldb.SCOPE_SUBTREE, flt, list(attrs)))

    def account(self):
        r = self.find("(sAMAccountName=%s)" % ldb.binary_encode(CONFIG["account"]), ["description"])
        if r and str(r[0].get("description", "")) != MARK:
            fail("The account %s exists already and was not created by this script" % CONFIG["account"])
        return r[0].dn if r else None

    def create_account(self):
        spn = "HTTP/" + CONFIG["fqdn"]
        dn = self.account()
        for e in self.find("(servicePrincipalName=%s)" % ldb.binary_encode(spn)):
            if e.dn != dn:
                fail("%s already belongs to %s. Use a host name of its own for the "
                     "enrollment service (DNS A record)." % (spn, e.dn))
        if dn is None:
            pw = base64.b64encode(os.urandom(48)).decode() + "aA1!"
            self.sam.newuser(CONFIG["account"], pw, description=MARK)
            dn = self.account()
            print("Created account %s" % dn)
        m = ldb.Message(dn)
        # normal account, password does not expire, not trusted for delegation
        m["uac"] = ldb.MessageElement(str(0x200 | 0x10000), ldb.FLAG_MOD_REPLACE, "userAccountControl")
        # AES only
        m["enc"] = ldb.MessageElement("24", ldb.FLAG_MOD_REPLACE, "msDS-SupportedEncryptionTypes")
        m["spn"] = ldb.MessageElement(spn, ldb.FLAG_MOD_REPLACE, "servicePrincipalName")
        self.sam.modify(m)
        out = os.path.abspath(self.o.keytab)
        if os.path.exists(out):
            os.unlink(out)
        old = os.umask(0o077)
        for p in (CONFIG["account"], spn):
            tool("domain", "exportkeytab", out, "--principal=" + p)
        os.umask(old)
        os.chmod(out, 0o600)
        print("Wrote keytab %s" % out)

    # -- certificate in the directory -----------------------------------

    def put(self, dn, classes, attrs):
        """Create the object or replace the given attributes."""
        try:
            self.sam.search(dn, ldb.SCOPE_BASE, attrs=["cn"])
            m = ldb.Message(ldb.Dn(self.sam, dn))
            for k, v in attrs.items():
                m[k] = ldb.MessageElement(v, ldb.FLAG_MOD_REPLACE, k)
            self.sam.modify(m)
            print("Updated %s" % dn)
        except ldb.LdbError as e:
            if e.args[0] != ldb.ERR_NO_SUCH_OBJECT:
                raise
            m = {"dn": dn, "objectClass": classes}
            m.update(attrs)
            self.sam.add(m)
            print("Created %s" % dn)

    def container(self, dn):
        try:
            self.sam.search(dn, ldb.SCOPE_BASE, attrs=["cn"])
        except ldb.LdbError as e:
            if e.args[0] != ldb.ERR_NO_SUCH_OBJECT:
                raise
            self.sam.add({"dn": dn, "objectClass": "container"})

    def objects(self):
        cn = "CN=%s," % CONFIG["ca_name"]
        return [cn + "CN=Certification Authorities," + self.pks,
                cn + "CN=AIA," + self.pks,
                cn + "CN=Enrollment Services," + self.pks]

    def publish(self):
        self.container(self.pks)
        root, aia, es = self.objects()
        ca = {"cACertificate": self.der, "authorityRevocationList": b"\x00",
              "certificateRevocationList": b"\x00"}
        for dn in (root, aia):
            self.container(dn.split(",", 1)[1])
            self.put(dn, ["top", "certificationAuthority"], ca)
        # Domain members with Samba find the enrollment server here. Without
        # certificateTemplates Windows does not try to reach it over DCOM.
        self.container(es.split(",", 1)[1])
        self.put(es, ["top", "pKIEnrollmentService"],
                 {"cACertificate": self.der, "dNSHostName": CONFIG["fqdn"],
                  "displayName": CONFIG["ca_name"]})
        self.ntauth(self.o.ntauth)

    def ntauth(self, add):
        dn = "CN=NTAuthCertificates," + self.pks
        try:
            r = self.sam.search(dn, ldb.SCOPE_BASE, attrs=["cACertificate"])[0]
            have = [bytes(v) for v in r.get("cACertificate", [])]
        except ldb.LdbError as e:
            if e.args[0] != ldb.ERR_NO_SUCH_OBJECT:
                raise
            if add:
                self.put(dn, ["top", "certificationAuthority"],
                         {"cACertificate": self.der, "authorityRevocationList": b"\x00",
                          "certificateRevocationList": b"\x00"})
            return
        if add and self.der not in have:
            m = ldb.Message(ldb.Dn(self.sam, dn))
            m["c"] = ldb.MessageElement(self.der, ldb.FLAG_MOD_ADD, "cACertificate")
            self.sam.modify(m)
            print("Added the certificate to %s" % dn)
        elif self.o.remove and self.der in have:
            m = ldb.Message(ldb.Dn(self.sam, dn))
            if len(have) > 1:
                m["c"] = ldb.MessageElement(self.der, ldb.FLAG_MOD_DELETE, "cACertificate")
            else:	# the attribute is mandatory
                m["c"] = ldb.MessageElement(b"\x00", ldb.FLAG_MOD_REPLACE, "cACertificate")
            self.sam.modify(m)
            print("Removed the certificate from %s" % dn)

    # -- group policy ---------------------------------------------------

    def login(self):
        """samba-tool gpo writes to SYSVOL over SMB and needs a real login."""
        if self.ccache:
            return
        fd, self.ccache = tempfile.mkstemp(prefix="krb5cc_ca_")
        os.close(fd)
        user = self.o.admin
        pw = os.environ.get("PASSWD") or getpass.getpass("Password of %s@%s: " % (user, self.realm))
        self.env = dict(os.environ, KRB5CCNAME="FILE:" + self.ccache)
        self.env.pop("PASSWD", None)
        r = subprocess.run(["kinit", "%s@%s" % (user, self.realm)], input=pw + "\n", text=True,
                           env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if r.returncode:
            fail("Login of %s failed: %s" % (user, r.stdout.strip()))

    def gpo(self, *args):
        self.login()
        return tool("gpo", *args, "--use-krb5-ccache=" + self.ccache, env=self.env)

    def find_gpo(self):
        r = self.find("(&(objectClass=groupPolicyContainer)(displayName=%s))" %
                      ldb.binary_encode(self.gpo_name), ["cn"])
        return str(r[0]["cn"][0]) if r else None

    def policy(self):
        root = self.sam.search(self.sam.get_root_basedn(), ldb.SCOPE_BASE, attrs=["objectGUID"])[0]
        ad_id = "{%s}" % str(ndr_unpack(misc.GUID, root["objectGUID"][0])).upper()
        own_id = "{%s}" % CONFIG["policy_id"]
        res = []

        def add(key, name, typ, data, cls=("MACHINE", "USER")):
            for c in cls:
                res.append({"keyname": key, "valuename": name, "class": c, "type": typ, "data": data})

        # enroll, renew and tidy up
        add(AE, "AEPolicy", "REG_DWORD", 7)
        add(AE, "OfflineExpirationPercent", "REG_DWORD", 10)
        add(AE, "OfflineExpirationStoreNames", "REG_SZ", "MY")
        # The directory first: Samba stops after the first policy server
        servers = [("LDAP:", ad_id, "Active Directory Enrollment Policy"),
                   (CONFIG["cep_url"], own_id, CONFIG["ca_name"])]
        for n, (url, pid, name) in enumerate(servers):
            key = PS + "\\" + hashlib.sha1(url.lower().encode("utf-16-le")).hexdigest()
            add(key, "URL", "REG_SZ", url)
            add(key, "PolicyID", "REG_SZ", pid)
            add(key, "FriendlyName", "REG_SZ", name)
            add(key, "Flags", "REG_DWORD", 0x14)	# automatic enrollment, client ID
            add(key, "AuthFlags", "REG_DWORD", 2)	# Kerberos
            add(key, "Cost", "REG_DWORD", 0x7ffffffd + n)
        add(PS, "", "REG_SZ", own_id)
        # Trusted root certificate
        sha1 = hashlib.sha1(self.der).digest()
        blob = (struct.pack("<III", 3, 1, len(sha1)) + sha1 +
                struct.pack("<III", 32, 1, len(self.der)) + self.der)
        add("Software\\Policies\\Microsoft\\SystemCertificates\\Root\\Certificates\\" +
            sha1.hex().upper(), "Blob", "REG_BINARY", list(blob), ("MACHINE",))
        return res

    def create_gpo(self):
        guid = self.find_gpo()
        if guid is None:
            out = self.gpo("create", self.gpo_name)
            m = re.search(r"\{[0-9A-Fa-f-]{36}\}", out)
            if not m:
                fail("samba-tool gpo create: " + out)
            guid = m.group(0)
            print("Created group policy %s %s" % (self.gpo_name, guid))
        with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
            json.dump(self.policy(), f)
            f.flush()
            self.gpo("load", guid, "--content=" + f.name, "--replace")
        print("Group policy written")
        if self.o.link:
            target = self.base if self.o.link == "domain" else self.o.link
            self.gpo("setlink", target, guid)
            print("Linked to %s" % target)
        else:
            links = self.find("(gPLink=*%s*)" % ldb.binary_encode(guid))
            if links:
                print("Linked to: " + "; ".join(str(e.dn) for e in links))
            else:
                print("The group policy is NOT linked yet. Link it to the domain or to a test OU,\n"
                      "e.g.: samba-tool gpo setlink 'OU=Test,%s' '%s' -UAdministrator" % (self.base, guid))

    # -- main -----------------------------------------------------------

    def run(self):
        print("Service: %s\nAccount: %s, HTTP/%s\nCA: %s\n" %
              (CONFIG["cep_url"], CONFIG["account"], CONFIG["fqdn"], CONFIG["ca_name"]))
        if self.o.remove:
            if not self.o.no_gpo and self.find_gpo():
                self.gpo("del", self.find_gpo())
                print("Deleted group policy %s" % self.gpo_name)
            self.ntauth(False)
            for dn in self.objects():
                try:
                    self.sam.delete(dn)
                    print("Deleted %s" % dn)
                except ldb.LdbError as e:
                    if e.args[0] != ldb.ERR_NO_SUCH_OBJECT:
                        raise
            dn = self.account()
            if dn:
                self.sam.delete(dn)
                print("Deleted %s" % dn)
            return
        if not self.o.no_gpo:
            self.login()		# ask before anything is changed
        self.create_account()
        self.publish()
        if not self.o.no_gpo:
            self.create_gpo()
        print("\nDone. Upload %s in the module (page Automatic enrollment), then delete the file."
              % os.path.abspath(self.o.keytab))


p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
p.add_argument("--keytab", default="webmin-ca.keytab", help="where to write the keytab")
p.add_argument("--admin", default="Administrator", help="account that may create group policies")
p.add_argument("--link", nargs="?", const="domain", metavar="DN",
               help="link the group policy to the whole domain, or to the given OU")
p.add_argument("--no-gpo", action="store_true", help="do not touch group policies")
p.add_argument("--ntauth", action="store_true",
               help="also trust the CA for logons to the domain (smart cards, NPS). Whoever "
                    "controls the CA can then log on as anybody.")
p.add_argument("--remove", action="store_true", help="remove everything again")
opts = p.parse_args()
if os.geteuid() != 0:
    fail("Please run as root")
s = Setup(opts)
try:
    s.run()
finally:
    if s.ccache:
        os.unlink(s.ccache)
