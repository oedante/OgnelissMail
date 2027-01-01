"""Тестовый удостоверяющий центр для test/unit/smime_org_ca_test.dart.
Запуск: python3 tool/dev/smime_test_ca.py test/fixtures/smime/ca (нужен пакет cryptography).
Ключи центров не сохраняются: новые образцы — только все вместе."""
import sys, datetime as d
from cryptography import x509
from cryptography.x509.oid import NameOID, ExtendedKeyUsageOID as EKU
from cryptography.hazmat.primitives import hashes, serialization as s
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
out=sys.argv[1]
U=d.timezone.utc
A,B=d.datetime(2026,1,1,tzinfo=U),d.datetime(2099,1,1,tzinfo=U)
key=lambda n=2048: rsa.generate_private_key(public_exponent=65537,key_size=n)
name=lambda cn: x509.Name([x509.NameAttribute(NameOID.ORGANIZATION_NAME,'Corp'),x509.NameAttribute(NameOID.COMMON_NAME,cn)])
def ku(**k):
    base=dict(digital_signature=False,content_commitment=False,key_encipherment=False,data_encipherment=False,key_agreement=False,key_cert_sign=False,crl_sign=False,encipher_only=False,decipher_only=False)
    base.update(k); return x509.KeyUsage(**base)
def dp(u): return x509.CRLDistributionPoints([x509.DistributionPoint([x509.UniformResourceIdentifier(u)],None,None,None)])
def cert(cn,k,issuer,ik,serial,exts,a=A,b=B,h=hashes.SHA256()):
    c=x509.CertificateBuilder().subject_name(name(cn)).issuer_name(issuer).public_key(k.public_key()).serial_number(serial).not_valid_before(a).not_valid_after(b)
    for e,crit in exts: c=c.add_extension(e,crit)
    return c.sign(ik,h)
def ca(pl=None): return [(x509.BasicConstraints(True,pl),True),(ku(key_cert_sign=True,crl_sign=True),True)]
MAIL=x509.ExtendedKeyUsage([EKU.EMAIL_PROTECTION])
def leaf(mail='peer@corp.test',url='http://pki.corp.test/sub.crl',eku=MAIL,**k):
    k=k or dict(digital_signature=True,key_encipherment=True)
    return [(x509.BasicConstraints(False,None),True),(ku(**k),True),(eku,False),(x509.SubjectAlternativeName([x509.RFC822Name(mail)]),False),(dp(url),False)]
def save(n,c):
    open(f'{out}/{n}.der','wb').write(c.public_bytes(s.Encoding.DER))
def p12(n,k,c,chain):
    enc=s.BestAvailableEncryption(b'secret')
    open(f'{out}/{n}.p12','wb').write(pkcs12.serialize_key_and_certificates(b'x',k,c,chain,enc))
rk,sk,ok=key(),key(),key()
root=cert('Corp Root',rk,name('Corp Root'),rk,1,ca())
sub=cert('Corp Mail CA',sk,name('Corp Root'),rk,2,ca(0)+[(dp('http://pki.corp.test/root.crl'),False)])
fake=cert('Corp Root',ok,name('Corp Root'),ok,1,ca())
SUB=name('Corp Mail CA')
open(f'{out}/root.pem','wb').write(root.public_bytes(s.Encoding.PEM))
save('sub',sub); save('fake_root',fake)
pk,nk,vk,gk,ek=key(),key(),key(),key(),key()
peer=cert('Peer',pk,SUB,sk,11,leaf()); save('peer',peer); p12('peer',pk,peer,[sub])
later=d.datetime(2026,6,1,tzinfo=U)
newer=cert('Peer',nk,SUB,sk,12,leaf(),a=later); save('peer_new',newer); p12('peer_new',nk,newer,[sub])
rev=cert('Peer',vk,SUB,sk,13,leaf()); save('revoked',rev); p12('revoked',vk,rev,[sub])
sig=cert('Peer',gk,SUB,sk,14,leaf(digital_signature=True))
encr=cert('Peer',ek,SUB,sk,15,leaf(key_encipherment=True))
save('enc_only',encr); save('sign_only',sig); p12('sign_only',gk,sig,[sub,encr])
strk=key(); st=cert('Peer',strk,name('Corp Root'),ok,11,leaf(url='http://evil.test/x.crl')); save('stranger',st); p12('stranger',strk,st,[fake])
# не центр, а выпустил сертификат
save('by_peer',cert('Boss',strk,name('Peer'),pk,21,leaf('boss@corp.test')))
# не для почты, ограничение имён, непонятное критическое, SHA-1, короткий ключ, глубже pathLen
save('web',cert('Peer',strk,SUB,sk,22,leaf(eku=x509.ExtendedKeyUsage([EKU.SERVER_AUTH]))))
save('critical',cert('Peer',strk,SUB,sk,23,leaf()+[(x509.UnrecognizedExtension(x509.ObjectIdentifier('1.2.3.4'),b'\x05\x00'),True)]))
mk=key()
save('constrained',cert('Corp Limited CA',mk,name('Corp Root'),rk,3,ca()+[(x509.NameConstraints([x509.RFC822Name('corp.test')],None),True)]))
save('by_constrained',cert('Peer',strk,name('Corp Limited CA'),mk,24,leaf()))
dk=key()
save('deep',cert('Corp Deep CA',dk,SUB,sk,4,ca())); save('by_deep',cert('Peer',strk,name('Corp Deep CA'),dk,25,leaf()))
wk=key(1024)
save('weak',cert('Corp Weak CA',wk,name('Corp Root'),rk,5,ca())); save('by_weak',cert('Peer',strk,name('Corp Weak CA'),wk,26,leaf()))
save('expired',cert('Peer',strk,SUB,sk,27,leaf(),b=d.datetime(2026,7,1,tzinfo=U)))
# списки отозванных
def crl(n,iss,ik,serials,a=A,b=B,exts=()):
    c=x509.CertificateRevocationListBuilder().issuer_name(iss).last_update(a).next_update(b)
    for x in serials: c=c.add_revoked_certificate(x509.RevokedCertificateBuilder().serial_number(x).revocation_date(later).build())
    for e,crit in exts: c=c.add_extension(e,crit)
    open(f'{out}/{n}.crl','wb').write(c.sign(ik,hashes.SHA256()).public_bytes(s.Encoding.DER))
def idp(url=None,user=False,cas=False,reasons=None,ind=False):
    return x509.IssuingDistributionPoint([x509.UniformResourceIdentifier(url)] if url else None,None,user,cas,reasons,ind,False)
crl('root',name('Corp Root'),rk,[99])
crl('sub',SUB,sk,[13,500])
crl('sub_clean',SUB,sk,[])
crl('sub_old',SUB,sk,[],b=later)
crl('sub_forged',SUB,ok,[])
crl('sub_delta',SUB,sk,[],exts=[(x509.DeltaCRLIndicator(7),True)])
crl('sub_part',SUB,sk,[],exts=[(idp('http://pki.corp.test/sub.crl',user=True),True)])
crl('sub_other_part',SUB,sk,[],exts=[(idp('http://pki.corp.test/other.crl'),True)])
crl('sub_cas',SUB,sk,[],exts=[(idp(cas=True),True)])
crl('sub_reasons',SUB,sk,[],exts=[(idp('http://pki.corp.test/sub.crl',reasons=frozenset([x509.ReasonFlags.superseded])),True)])
crl('root_sub_revoked',name('Corp Root'),rk,[2])
