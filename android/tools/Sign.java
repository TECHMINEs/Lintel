import com.android.apksig.ApkSigner;
import com.android.apksig.ApkVerifier;
import java.io.File;
import java.nio.file.Files;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.util.List;

/** Signs the app and checks the signature:  Sign unsigned.apk signed.apk keystore word */
final class Sign {
    public static void main(String[] a) throws Exception {
        char[] word = Files.readString(new File(a[3]).toPath()).trim().toCharArray(); KeyStore k = KeyStore.getInstance(new File(a[2]), word);
        var signer = new ApkSigner.SignerConfig.Builder("storey", (PrivateKey) k.getKey("storey", word), List.of((X509Certificate) k.getCertificate("storey"))).build();
        new ApkSigner.Builder(List.of(signer)).setInputApk(new File(a[0])).setOutputApk(new File(a[1])).setMinSdkVersion(26).build().sign();
        var v = new ApkVerifier.Builder(new File(a[1])).setMinCheckedPlatformVersion(26).build().verify(); if (!v.isVerified()) throw new IllegalStateException(v.getErrors().toString());
        System.out.println("signed and checked, schemes 2: " + v.isVerifiedUsingV2Scheme() + ", 3: " + v.isVerifiedUsingV3Scheme());
    }
}
