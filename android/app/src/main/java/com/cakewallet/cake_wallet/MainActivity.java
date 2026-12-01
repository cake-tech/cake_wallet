package com.cakewallet.cake_wallet;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

public class MainActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        startActivity(new Intent(this, WalletActivity.class).putExtras(getIntent()));
        finish();
    }
}
