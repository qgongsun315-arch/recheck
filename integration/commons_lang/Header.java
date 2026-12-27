import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import org.apache.commons.lang3.CharEncoding;

@SuppressWarnings("deprecation")
public final class Header {
    public static void main(String[] args) throws ReflectiveOperationException {
        String header = "charset=" + CharEncoding.UTF_8;
        // Reflection independently checks the loaded provider, even for an inlined access.
        String loaded = (String) CharEncoding.class.getField("UTF_8").get(null);
        if (!Charset.forName(loaded).equals(StandardCharsets.UTF_8)) {
            throw new IllegalStateException("Expected a UTF-8 alias");
        }
        System.out.println(loaded + "\t" + header);
    }
}
