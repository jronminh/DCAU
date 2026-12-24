package org.dcau.installer;

import android.content.Context;
import android.content.res.TypedArray;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.TextView;

/** The few views the app is made of. */
final class Views {
    private Views() {
    }

    static int dp(Context context, int value) {
        return (int) TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, value, context.getResources().getDisplayMetrics());
    }

    static Drawable drawable(Context context, int attribute) {
        TypedArray style = context.obtainStyledAttributes(new int[] {attribute});
        Drawable drawable = style.getDrawable(0);
        style.recycle();
        return drawable;
    }

    static LinearLayout column(Context context) {
        LinearLayout view = new LinearLayout(context);
        view.setOrientation(LinearLayout.VERTICAL);
        return view;
    }

    /** A column that reacts to taps. */
    static LinearLayout row(Context context, Runnable click) {
        LinearLayout view = column(context);
        view.setPadding(dp(context, 20), dp(context, 12), dp(context, 20), dp(context, 12));
        view.setBackground(drawable(context, android.R.attr.selectableItemBackground));
        view.setOnClickListener(v -> click.run());
        return view;
    }

    static TextView label(Context context, String text, int size) {
        TextView view = new TextView(context);
        view.setText(text);
        view.setTextSize(TypedValue.COMPLEX_UNIT_SP, size);
        TypedArray style = context.obtainStyledAttributes(new int[] {android.R.attr.textColorPrimary});
        view.setTextColor(style.getColorStateList(0));
        style.recycle();
        return view;
    }

    static TextView faint(Context context, String text) {
        TextView view = label(context, text, 14);
        view.setAlpha(0.7f);
        return view;
    }

    static TextView code(Context context, String text) {
        TextView view = label(context, text, 13);
        view.setTypeface(Typeface.MONOSPACE);
        return view;
    }

    static ImageButton button(Context context, int icon, String description, Runnable click) {
        ImageButton view = new ImageButton(context);
        view.setImageResource(icon);
        view.setContentDescription(description);
        view.setBackground(drawable(context, android.R.attr.selectableItemBackgroundBorderless));
        view.setMinimumWidth(dp(context, 48));
        view.setMinimumHeight(dp(context, 48));
        view.setOnClickListener(v -> click.run());
        return view;
    }

    /** A rounded area that stands out a little from what is behind it. */
    static LinearLayout panel(Context context) {
        LinearLayout view = column(context);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(0x1F808080);
        shape.setCornerRadius(dp(context, 12));
        view.setBackground(shape);
        return view;
    }
}
