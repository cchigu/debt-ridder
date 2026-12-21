package com.cchigu.debt_ridder

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Home-screen widget: safe to spend until payday and the next bill. The app
 * saves the text (lib/logic/widget_summary.dart) whenever its data changes;
 * this only draws it. Tapping it opens the app.
 */
class SafeToSpendWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.safe_to_spend_widget).apply {
                fun text(key: String) = widgetData.getString(key, null) ?: ""
                val amount = text("amount")
                setTextViewText(R.id.widget_title, text("title").ifEmpty { "Debt Ridder" })
                setTextViewText(R.id.widget_amount, amount.ifEmpty { "Open the app" })
                setTextColor(
                    R.id.widget_amount,
                    context.getColor(if (text("negative") == "1") R.color.widget_negative else R.color.widget_positive),
                )
                show(R.id.widget_per_day, text("perDay"))
                show(R.id.widget_next_bill, text("nextBill"))
                show(R.id.widget_warning, text("warning"))
                show(R.id.widget_updated, text("updated"))
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun RemoteViews.show(viewId: Int, value: String) {
        setTextViewText(viewId, value)
        setViewVisibility(viewId, if (value.isEmpty()) View.GONE else View.VISIBLE)
    }
}
