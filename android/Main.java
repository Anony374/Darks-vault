package app.codexyl.rollcall;
import android.app.Activity;
import android.os.*;
import android.webkit.*;
import android.hardware.biometrics.BiometricPrompt;

public final class Main extends Activity {
    WebView view;
    boolean pending;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        view = new WebView(this);
        view.setFitsSystemWindows(true);
        setContentView(view);
        view.getSettings().setJavaScriptEnabled(true);
        view.getSettings().setAllowFileAccess(false);
        view.getSettings().setAllowContentAccess(false);
        view.setWebChromeClient(new WebChromeClient());
        view.setWebViewClient(new WebViewClient(){
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r){
                if(!"appassets.androidplatform.net".equals(r.getUrl().getHost()))return null;
                String path=r.getUrl().getPath().substring(1);
                if(path.equals("index.html")||path.equals("config.js")||path.equals("app.js")){
                    try{return new WebResourceResponse(path.endsWith(".js")?"application/javascript":"text/html","UTF-8",getAssets().open(path));}
                    catch(java.io.IOException ignored){}
                }
                return new WebResourceResponse("text/plain","UTF-8",null);
            }
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r){return true;}
        });
        view.addJavascriptInterface(this,"Phone");
        view.loadUrl("https://appassets.androidplatform.net/index.html");
    }
    @JavascriptInterface public void verify(){
        runOnUiThread(()->{
            if(pending)return;
            pending=true;
            if(Build.VERSION.SDK_INT<28){done(false);return;}
            try{
                new BiometricPrompt.Builder(this).setTitle("Confirm attendance")
                    .setNegativeButton("Cancel",getMainExecutor(),(dialog,which)->done(false))
                    .build().authenticate(new CancellationSignal(),getMainExecutor(),new BiometricPrompt.AuthenticationCallback(){
                        public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result){done(true);}
                        public void onAuthenticationError(int code,CharSequence msg){done(false);}
                    });
            }catch(RuntimeException e){done(false);}
        });
    }
    void done(boolean ok){
        pending=false;
        view.evaluateJavascript("confirmed("+ok+")",null);
    }
}
