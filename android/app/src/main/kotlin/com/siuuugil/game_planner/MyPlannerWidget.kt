package com.siuuugil.game_planner

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray

/**
 * 홈 화면 위젯: 앱이 저장한 오늘 요약(w_title, w_body)과 바로 끝낼 수 있는 줄(w_items)을 보여 준다.
 * 동그라미를 누르면 앱을 열지 않고 Dart 백그라운드 콜백(myplanner://check?i=…)으로 끝냄, 나머지를 누르면 앱을 연다.
 */
class MyPlannerWidget : HomeWidgetProvider() {
    private val rows = intArrayOf(R.id.widget_row0, R.id.widget_row1, R.id.widget_row2, R.id.widget_row3)
    private val checks = intArrayOf(R.id.widget_check0, R.id.widget_check1, R.id.widget_check2, R.id.widget_check3)
    private val texts = intArrayOf(R.id.widget_text0, R.id.widget_text1, R.id.widget_text2, R.id.widget_text3)

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val items = try {
            JSONArray(widgetData.getString("w_items", "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.myplanner_widget).apply {
                setTextViewText(R.id.widget_title, widgetData.getString("w_title", "마이플래너"))
                val body = widgetData.getString("w_body", "앱을 한 번 열면 오늘 일정이 보여요") ?: ""
                setTextViewText(R.id.widget_body, body)
                setViewVisibility(R.id.widget_body, if (body.isEmpty()) View.GONE else View.VISIBLE)
                val open = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.widget_root, open)
                for (i in rows.indices) {
                    val item = if (i < items.length()) items.optJSONObject(i) else null
                    if (item == null) {
                        setViewVisibility(rows[i], View.GONE)
                        continue
                    }
                    setViewVisibility(rows[i], View.VISIBLE)
                    setTextViewText(texts[i], item.optString("t"))
                    setOnClickPendingIntent(texts[i], open)
                    val uri = Uri.parse("myplanner://check?i=" + Uri.encode(item.optString("i")))
                    setOnClickPendingIntent(checks[i], HomeWidgetBackgroundIntent.getBroadcast(context, uri))
                }
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
