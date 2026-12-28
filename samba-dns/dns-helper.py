#!/usr/bin/python3
# dns-helper.py
# Reads and changes DNS records of an AD-integrated zone over the DNS
# management RPC interface (MS-DNSP) - the one Windows' DNS Manager and
# 'samba-tool dns' use. It exists because samba-tool cannot set a TTL, cannot
# address TXT records with several strings, prints names of replication
# conflicts across two lines, and needs one start per name to list a zone.
#
#   dns-helper.py list   SERVER ZONE
#   dns-helper.py add    SERVER ZONE NAME TYPE --new=F ... [--ttl=N]
#   dns-helper.py delete SERVER ZONE NAME TYPE --old=F ...
#   dns-helper.py change SERVER ZONE NAME TYPE --old=F ... --new=F ...
#                        [--ttl=N] [--newname=NAME] [--newtype=TYPE]
#   dns-helper.py static SERVER ZONE [--before=STAMP] NAME ...
#                                remove the time stamps of these names, or only
#                                those up to STAMP: such records never age
#   dns-helper.py scavenge       on a domain controller: delete the outdated
#                                records of all zones with aging, right now
#
# plus samba-tool's credential options. NAME is relative to the zone, '@' is
# the zone itself. Fields (F) per type, in zone file order:
#   A AAAA CNAME NS PTR: value     MX: priority target
#   SRV: priority weight port target     TXT: one field per string
#   SOA: primary mailbox serial refresh retry expire minimum
#
# 'list' prints "R<TAB>name<TAB>type<TAB>ttl<TAB>timestamp<TAB>field..." with
# percent-encoded values; the timestamp is in hours since 1601, 0 = static.

import optparse
import os
import sys
from socket import AF_INET, AF_INET6, inet_ntop, inet_pton
from urllib.parse import quote

import samba.getopt as options
from samba import WERRORError, werror
from samba.dcerpc import dnsp, dnsserver

VER = dnsserver.DNS_CLIENT_VERSION_LONGHORN
TYPES = {t: getattr(dnsp, 'DNS_TYPE_' + t) for t in
         ('A', 'AAAA', 'CNAME', 'NS', 'PTR', 'MX', 'SRV', 'TXT', 'SOA')}
NAMES = {v: k for k, v in TYPES.items()}
FIELDS = {'MX': 2, 'SRV': 4, 'SOA': 7}


class Failure(Exception):
    pass


def rpc_name(s):
    n = dnsserver.DNS_RPC_NAME()
    n.str = s
    n.len = len(s.encode('utf-8', 'surrogateescape'))
    return n


def number(s, top):
    if not s.isdigit() or int(s) > top:
        raise Failure('INVALID_NUMBER: %s (0-%d)' % (s, top))
    return int(s)


def build(rtype, f):
    """Record of the given type from its fields"""
    if rtype not in TYPES:
        raise Failure('UNSUPPORTED_TYPE: ' + rtype)
    if rtype != 'TXT' and len(f) != FIELDS.get(rtype, 1) or not f:
        raise Failure('INVALID_DATA: ' + ' '.join(f))
    rec = dnsserver.DNS_RPC_RECORD()
    rec.wType = TYPES[rtype]
    rec.dwFlags = dnsp.DNS_RANK_ZONE
    rec.dwSerial = 1
    rec.dwTtlSeconds = 900
    if rtype in ('A', 'AAAA'):
        fam = AF_INET if rtype == 'A' else AF_INET6
        try:
            rec.data = inet_ntop(fam, inet_pton(fam, f[0]))
        except OSError:
            raise Failure('INVALID_ADDRESS: ' + f[0])
    elif rtype == 'MX':
        d = dnsserver.DNS_RPC_RECORD_NAME_PREFERENCE()
        d.wPreference = number(f[0], 65535)
        d.nameExchange = rpc_name(f[1])
        rec.data = d
    elif rtype == 'SRV':
        d = dnsserver.DNS_RPC_RECORD_SRV()
        d.wPriority, d.wWeight, d.wPort = [number(x, 65535) for x in f[:3]]
        d.nameTarget = rpc_name(f[3])
        rec.data = d
    elif rtype == 'SOA':
        d = dnsserver.DNS_RPC_RECORD_SOA()
        d.NamePrimaryServer = rpc_name(f[0])
        d.ZoneAdministratorEmail = rpc_name(f[1])
        (d.dwSerialNo, d.dwRefresh, d.dwRetry, d.dwExpire,
         d.dwMinimumTtl) = [number(x, 4294967295) for x in f[2:]]
        rec.dwFlags |= dnsp.DNS_RPC_FLAG_AUTH_ZONE_ROOT
        rec.data = d
    elif rtype == 'TXT':
        d = dnsserver.DNS_RPC_RECORD_STRING()
        d.count = len(f)
        d.str = [rpc_name(x) for x in f]
        rec.data = d
    else:
        rec.data = rpc_name(f[0])
    return rec


def fields(rec):
    """The fields of a record, as strings"""
    t, d = NAMES.get(rec.wType), rec.data
    if t == 'AAAA':
        return [inet_ntop(AF_INET6, inet_pton(AF_INET6, d))]
    if t == 'A':
        return [d]
    if t == 'MX':
        return [str(d.wPreference), d.nameExchange.str]
    if t == 'SRV':
        return [str(d.wPriority), str(d.wWeight), str(d.wPort),
                d.nameTarget.str]
    if t == 'SOA':
        return [d.NamePrimaryServer.str, d.ZoneAdministratorEmail.str] + [
            str(x) for x in (d.dwSerialNo, d.dwRefresh, d.dwRetry,
                             d.dwExpire, d.dwMinimumTtl)]
    if t == 'TXT':
        return [s.str for s in d.str]
    if t:
        return [d.str]
    return []


def same(rtype, a, b):
    if rtype == 'SOA':
        return True             # one per zone; its serial changes all the time
    if rtype == 'AAAA':
        try:
            return inet_pton(AF_INET6, a[0]) == inet_pton(AF_INET6, b[0])
        except (OSError, IndexError):
            return False
    if rtype != 'TXT':
        a, b = [[x.rstrip('.').lower() for x in y] for y in (a, b)]
    return a == b


class Zone:
    def __init__(self, server, zone, lp, creds):
        self.server, self.zone, self.keep = server, zone, []
        addr = '127.0.0.1' if server.lower() == 'localhost' else server
        self.conn = dnsserver.dnsserver('ncacn_ip_tcp:%s[sign]' % addr,
                                        lp, creds)

    def query(self, name, rtype=dnsp.DNS_TYPE_ALL):
        """Nodes of a query: the name itself first, then its children"""
        try:
            _, res = self.conn.DnssrvEnumRecords2(
                VER, 0, self.server, self.zone, name, None, rtype,
                dnsserver.DNS_RPC_VIEW_AUTHORITY_DATA, None, None)
        except WERRORError as e:
            if e.args[0] == werror.WERR_DNS_ERROR_NAME_DOES_NOT_EXIST \
                    and name != '@':
                return []
            raise
        # The nodes live in the memory of the result: keep it, or the
        # bindings crash when they are used later
        self.keep.append(res)
        return res.rec if res else []

    def find(self, name, rtype, want):
        for node in self.query(name, TYPES[rtype])[:1]:
            for rec in node.records:
                if rec.wType == TYPES[rtype] and \
                        same(rtype, fields(rec), want):
                    return rec
        raise Failure('RECORD_NOT_FOUND')

    def check_cname(self, name, rtype, ignore=None):
        """A CNAME must be alone under its name. Windows refuses that, Samba
        does not"""
        for node in self.query(name)[:1]:
            for rec in node.records:
                t = NAMES.get(rec.wType)
                if rec.wType == 0 or (ignore and t == ignore[0]
                                      and same(t, fields(rec), ignore[1])):
                    continue
                if 'CNAME' in (rtype, t):
                    raise Failure('CNAME_COLLISION')

    def update(self, name, add=None, delete=None):
        bufs = []
        for rec in (add, delete):
            buf = None
            if rec is not None:
                buf = dnsserver.DNS_RPC_RECORD_BUF()
                buf.rec = rec
            bufs.append(buf)
        self.conn.DnssrvUpdateRecord2(VER, 0, self.server, self.zone, name,
                                      *bufs)

    def list(self):
        todo, seen = ['@'], {'@'}
        while todo:
            name = todo.pop()
            for node in self.query(name):
                child = node.dnsNodeName.str
                if child == '':
                    full = '' if name == '@' else name
                else:
                    full = child if name == '@' else child + '.' + name
                    if node.dwChildCount:
                        # Printed without its records here: ask again
                        if full.lower() not in seen:
                            seen.add(full.lower())
                            todo.append(full)
                        continue
                for rec in node.records:
                    if rec.wType == 0:
                        continue        # tombstone
                    out = [full, NAMES.get(rec.wType, 'TYPE%d' % rec.wType),
                           str(rec.dwTtlSeconds), str(rec.dwTimeStamp)]
                    out += fields(rec)
                    print('R\t' + '\t'.join(
                        quote(x, safe='', errors='surrogateescape')
                        for x in out))


def scavenge(lp):
    from samba import dsdb
    from samba.auth import system_session
    from samba.samdb import SamDB
    dsdb._scavenge_dns_records(SamDB(session_info=system_session(), lp=lp))


def make_static(server, zone, names, before, lp, creds):
    """Over LDAP: the RPC interface has no way to change a time stamp. (The
    options of 'samba-tool dns zoneoptions' miss zones like _msdcs, which
    live in the forest partition.)"""
    import ldb
    from samba.auth import system_session
    from samba.ndr import ndr_pack, ndr_unpack
    from samba.samdb import SamDB
    db = SamDB(url='ldap://' + server, session_info=system_session(),
               credentials=creds, lp=lp)
    want = {n.lower() for n in names}
    found = False
    for base in ('CN=MicrosoftDNS,DC=DomainDnsZones,%s' % db.domain_dn(),
                 'CN=MicrosoftDNS,DC=ForestDnsZones,%s'
                 % db.get_root_basedn(),
                 'CN=MicrosoftDNS,CN=System,%s' % db.domain_dn()):
        top = ldb.Dn(db, base)
        top.add_child('DC=X')
        top.set_component(0, 'DC', zone)
        try:
            nodes = db.search(base=top, scope=ldb.SCOPE_ONELEVEL,
                              expression='(objectClass=dnsNode)',
                              attrs=['name', 'dnsRecord'])
        except ldb.LdbError as e:
            if e.args[0] == ldb.ERR_NO_SUCH_OBJECT:
                continue
            raise
        found = True
        for node in nodes:
            if str(node['name'][0]).lower() not in want or \
                    'dnsRecord' not in node:
                continue
            old, new = [bytes(v) for v in node['dnsRecord']], []
            for v in old:
                rec = ndr_unpack(dnsp.DnssrvRpcRecord, v)
                if rec.wType != 0 and rec.dwTimeStamp and \
                        (before is None or rec.dwTimeStamp <= before):
                    rec.dwTimeStamp = 0
                    v = ndr_pack(rec)
                new.append(v)
            if new == old:
                continue
            # Fails if somebody changed the records in between
            m = ldb.Message(node.dn)
            m['a'] = ldb.MessageElement(old, ldb.FLAG_MOD_DELETE, 'dnsRecord')
            m['b'] = ldb.MessageElement(new, ldb.FLAG_MOD_ADD, 'dnsRecord')
            try:
                db.modify(m)
            except ldb.LdbError as e:
                raise Failure('%s: %s' % (node['name'][0], e.args[1]))
    if not found:
        raise Failure('ZONE_NOT_FOUND')


def main():
    parser = optparse.OptionParser('%prog list|add|delete|change SERVER ZONE '
                                   '[NAME TYPE] [options]')
    sambaopts = options.SambaOptions(parser)
    parser.add_option_group(sambaopts)
    credopts = options.CredentialsOptions(parser)
    parser.add_option_group(credopts)
    parser.add_option('--old', action='append', default=[])
    parser.add_option('--new', action='append', default=[])
    parser.add_option('--ttl', type='int')
    parser.add_option('--before', type='int')
    parser.add_option('--newname')
    parser.add_option('--newtype')
    opts, args = parser.parse_args()
    if args == ['scavenge']:
        scavenge(sambaopts.get_loadparm())
        return
    if args[:1] == ['static'] and len(args) > 3:
        lp = sambaopts.get_loadparm()
        make_static(args[1], args[2], args[3:], opts.before, lp,
                    credopts.get_credentials(lp))
        return
    if len(args) != (3 if args[:1] == ['list'] else 5):
        parser.error('wrong number of arguments')
    op, server, zone = args[:3]
    lp = sambaopts.get_loadparm()

    # Check the new data before anything is touched
    if op != 'list':
        name, rtype = args[3] or '@', args[4].upper()
        newname = name if opts.newname is None else opts.newname or '@'
        newtype = (opts.newtype or rtype).upper()
        new = build(newtype, opts.new) if op in ('add', 'change') else None
        if new is not None and opts.ttl is not None:
            new.dwTtlSeconds = number(str(opts.ttl), 2147483647)

    z = Zone(server, zone, lp, credopts.get_credentials(lp))
    if op == 'list':
        z.list()
    elif op == 'add':
        z.check_cname(name, rtype)
        z.update(name, add=new)
    elif op == 'delete':
        z.update(name, delete=z.find(name, rtype, opts.old))
    elif op == 'change':
        old = z.find(name, rtype, opts.old)
        if opts.ttl is None:
            new.dwTtlSeconds = old.dwTtlSeconds
        if rtype == 'SOA' and newtype == 'SOA' and opts.new[2] == opts.old[2]:
            new.data.dwSerialNo = old.data.dwSerialNo
        z.check_cname(newname, newtype, (rtype, opts.old)
                      if newname.lower() == name.lower() else None)
        if newname.lower() == name.lower() and newtype == rtype:
            new.dwFlags, new.dwSerial = old.dwFlags, old.dwSerial
            z.update(name, add=new, delete=old)
        elif newname.lower() == name.lower():
            # Another type under the same name: a CNAME cannot stand beside
            # other records, so the old one goes first - and comes back when
            # the new one is refused
            z.update(name, delete=old)
            try:
                z.update(newname, add=new)
            except Exception:
                z.update(name, add=old)
                raise
        else:
            z.update(newname, add=new)
            z.update(name, delete=old)
    else:
        parser.error('unknown operation')


try:
    main()
    sys.stdout.flush()
except Failure as e:
    sys.exit('ERROR: %s' % e)
except WERRORError as e:
    text = [k for k in dir(werror) if k.startswith('WERR_')
            and getattr(werror, k) == e.args[0]]
    sys.exit('ERROR: %s %s' % (' '.join(text[:1]), e.args[1]))
except RuntimeError as e:
    sys.exit('ERROR: %s' % (e.args[-1] if e.args else e))
except BrokenPipeError:
    os._exit(1)
