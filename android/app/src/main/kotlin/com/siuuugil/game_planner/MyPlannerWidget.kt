package com.siuuugil.game_planner

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** 홈 화면 위젯: 앱이 저장한 오늘 요약(w_title, w_body)을 보여 주고, 누르면 앱을 연다. */
class MyPlannerWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.myplanner_widget).apply {
                setTextViewText(R.id.widget_title, widgetData.getString("w_title", "마이플래너"))
                setTextViewText(R.id.widget_body, widgetData.getString("w_body", "앱을 한 번 열면 오늘 일정이 보여요"))
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
