#include <pebble.h>

#ifndef MESSAGE_KEY_TEMPERATURE
#define MESSAGE_KEY_TEMPERATURE 0
#define MESSAGE_KEY_WIND 1
#define MESSAGE_KEY_FORECAST 2
#define MESSAGE_KEY_VIBE_ON_DISCONNECT 3
#endif

#if defined(PBL_PLATFORM_EMERY)
  #define P_VAL(emery_val, gabbro_val, chalk_val, std_val) (emery_val)
#elif defined(PBL_PLATFORM_GABBRO)
  #define P_VAL(emery_val, gabbro_val, chalk_val, std_val) (gabbro_val)
#elif defined(PBL_ROUND)
  #define P_VAL(emery_val, gabbro_val, chalk_val, std_val) (chalk_val)
#else
  #define P_VAL(emery_val, gabbro_val, chalk_val, std_val) (std_val)
#endif

static Window *s_main_window;
static Layer *s_bg_layer;
static TextLayer *s_time_layer, *s_date_layer, *s_day_layer, *s_month_layer;
static TextLayer *s_temp_layer, *s_wind_layer;
static TextLayer *s_label_mode, *s_label_lvd, *s_label_atm;
static TextLayer *s_label_sync;
static TextLayer *s_label_ch, *s_label_band;

#if defined(PBL_HEALTH)
static TextLayer *s_health_layer;
static char s_health_buffer[32];
#endif

static int s_pad_x, s_pad_y;
static int s_panel_w;
static int s_top_h, s_upper_h, s_mid_h, s_lower_h, s_bot_h;

static int s_battery_level = 100;
static bool s_live_blink_state = false;
static bool s_vibe_on_disconnect = true;

static bool s_leds_swapped = false;
static bool s_quick_view_active = false;

#if defined(PBL_BW)
  #define C_CASE_BG       GColorLightGray
  #define C_CASE_TEXT     GColorBlack     
  #define C_CASE_MUTED    GColorBlack
  #define C_CASE_ACCENT   GColorBlack
  #define C_PANEL_BG      GColorBlack
  #define C_PANEL_TEXT    GColorWhite
  #define C_PANEL_MUTED   GColorWhite
  #define C_PANEL_ACCENT  GColorWhite
  #define C_SHADOW        GColorBlack
  #define C_HIGHLIGHT     GColorWhite
  #define C_SYNC_GREEN    GColorWhite
  #define C_BAND_GREEN    GColorBlack
#else
  #define C_CASE_BG       GColorDarkGray
  #define C_CASE_TEXT     GColorWhite
  #define C_CASE_MUTED    GColorLightGray
  #define C_CASE_ACCENT   GColorSunsetOrange
  #define C_PANEL_BG      GColorBlack
  #define C_PANEL_TEXT    GColorWhite
  #define C_PANEL_MUTED   GColorLightGray
  #define C_PANEL_ACCENT  GColorPictonBlue
  #define C_SHADOW        GColorBlack
  #define C_HIGHLIGHT     GColorWhite
  #define C_SYNC_GREEN    GColorMalachite
  #define C_BAND_GREEN    GColorMalachite
#endif

#define FONT_TIME  P_VAL(FONT_KEY_BITHAM_42_MEDIUM_NUMBERS, FONT_KEY_LECO_32_BOLD_NUMBERS, FONT_KEY_LECO_26_BOLD_NUMBERS_AM_PM, FONT_KEY_LECO_32_BOLD_NUMBERS)
#define FONT_TEMP  P_VAL(FONT_KEY_GOTHIC_28_BOLD, FONT_KEY_GOTHIC_24_BOLD, FONT_KEY_GOTHIC_18_BOLD, FONT_KEY_GOTHIC_24_BOLD)
#define FONT_DATE  P_VAL(FONT_KEY_LECO_26_BOLD_NUMBERS_AM_PM, FONT_KEY_LECO_20_BOLD_NUMBERS, FONT_KEY_LECO_20_BOLD_NUMBERS, FONT_KEY_LECO_20_BOLD_NUMBERS)
#define FONT_LABEL P_VAL(FONT_KEY_GOTHIC_18_BOLD, FONT_KEY_GOTHIC_18_BOLD, FONT_KEY_GOTHIC_14_BOLD, FONT_KEY_GOTHIC_14_BOLD)
#define FONT_SMALL P_VAL(FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_14)
#define FONT_TINY  P_VAL(FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_09, FONT_KEY_GOTHIC_09)
#define FONT_BOT   P_VAL(FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_14, FONT_KEY_GOTHIC_09, FONT_KEY_GOTHIC_14)

static void battery_callback(BatteryChargeState state) {
  s_battery_level = state.charge_percent;
  if(s_bg_layer) layer_mark_dirty(s_bg_layer);
}

static void accel_tap_handler(AccelAxisType axis, int32_t direction) {
  s_leds_swapped = !s_leds_swapped;
  if(s_bg_layer) layer_mark_dirty(s_bg_layer);
}

static void unobstructed_area_change_handler(AnimationProgress progress, void *context) {
  Layer *window_layer = window_get_root_layer(s_main_window);
  GRect bounds = layer_get_unobstructed_bounds(window_layer);
  GRect full_bounds = layer_get_bounds(window_layer);
  
  s_quick_view_active = (bounds.size.h < full_bounds.size.h);

  if (s_quick_view_active) {
    text_layer_set_text(s_label_atm, "ALERT");
    text_layer_set_text_color(s_label_atm, C_CASE_ACCENT); 
  } else {
    text_layer_set_text(s_label_atm, "ATMOSPHERIC");
    text_layer_set_text_color(s_label_atm, C_CASE_TEXT);   
  }

  layer_set_hidden(text_layer_get_layer(s_temp_layer), s_quick_view_active);
  layer_set_hidden(text_layer_get_layer(s_wind_layer), s_quick_view_active);
  layer_set_hidden(text_layer_get_layer(s_label_ch), s_quick_view_active);
  layer_set_hidden(text_layer_get_layer(s_label_band), s_quick_view_active);

#if defined(PBL_HEALTH)
  layer_set_hidden(text_layer_get_layer(s_health_layer), s_quick_view_active);
#endif

  if(s_bg_layer) layer_mark_dirty(s_bg_layer);
}

static void bluetooth_callback(bool connected) {
  if(!s_label_band) return;

  if(!connected) {
    text_layer_set_text(s_label_band, "OFFLINE");
    text_layer_set_text_color(s_label_band, C_CASE_ACCENT);
    if(s_vibe_on_disconnect) {
      vibes_long_pulse();
    }
  } else {
    text_layer_set_text(s_label_band, "SECURE");
    text_layer_set_text_color(s_label_band, C_BAND_GREEN);
    if(s_vibe_on_disconnect) {
      vibes_double_pulse();
    }
  }
}

static void inbox_received_callback(DictionaryIterator *iterator, void *context) {
  Tuple *temp_tuple = dict_find(iterator, MESSAGE_KEY_TEMPERATURE);
  if(temp_tuple) text_layer_set_text(s_temp_layer, temp_tuple->value->cstring);

  Tuple *wind_tuple = dict_find(iterator, MESSAGE_KEY_WIND);
  if(wind_tuple) text_layer_set_text(s_wind_layer, wind_tuple->value->cstring);

  Tuple *vibe_tuple = dict_find(iterator, MESSAGE_KEY_VIBE_ON_DISCONNECT);
  if(vibe_tuple) {
    s_vibe_on_disconnect = vibe_tuple->value->int32 == 1;
    persist_write_bool(MESSAGE_KEY_VIBE_ON_DISCONNECT, s_vibe_on_disconnect);
  }
}

#if defined(PBL_HEALTH)
static void update_health() {
  int hr = 0;
  int steps = 0;
  time_t start = time_start_of_today();
  time_t end = time(NULL);

  HealthServiceAccessibilityMask hr_mask = health_service_metric_accessible(HealthMetricHeartRateBPM, start, end);
  if(hr_mask & HealthServiceAccessibilityMaskAvailable) {
    hr = (int)health_service_peek_current_value(HealthMetricHeartRateBPM);
  }

  HealthServiceAccessibilityMask step_mask = health_service_metric_accessible(HealthMetricStepCount, start, end);
  if(step_mask & HealthServiceAccessibilityMaskAvailable) {
    steps = (int)health_service_sum_today(HealthMetricStepCount);
  }

  if (hr > 0 && steps > 0) {
    snprintf(s_health_buffer, sizeof(s_health_buffer), "H:%d S:%d", hr, steps);
  } else if (hr > 0) {
    snprintf(s_health_buffer, sizeof(s_health_buffer), "HR:%d", hr);
  } else if (steps > 0) {
    snprintf(s_health_buffer, sizeof(s_health_buffer), "STP:%d", steps);
  } else {
    snprintf(s_health_buffer, sizeof(s_health_buffer), "SYS OK");
  }

  if(s_health_layer) text_layer_set_text(s_health_layer, s_health_buffer);
}

static void health_handler(HealthEventType event, void *context) {
  if(event == HealthEventHeartRateUpdate || event == HealthEventMovementUpdate || event == HealthEventSignificantUpdate) {
    update_health();
  }
}
#endif

static void update_time() {
  time_t temp = time(NULL);
  struct tm *tick_time = localtime(&temp);

  static char s_time_buffer[8];
  strftime(s_time_buffer, sizeof(s_time_buffer), clock_is_24h_style() ? "%H:%M" : "%I:%M", tick_time);
  text_layer_set_text(s_time_layer, s_time_buffer);

  static char s_date_buffer[4];
  strftime(s_date_buffer, sizeof(s_date_buffer), "%d", tick_time);
  text_layer_set_text(s_date_layer, s_date_buffer);

  static char s_day_buffer[8];
  strftime(s_day_buffer, sizeof(s_day_buffer), "%a", tick_time);
  for (int i = 0; s_day_buffer[i] != '\0'; i++) {
    if(s_day_buffer[i] >= 'a' && s_day_buffer[i] <= 'z') s_day_buffer[i] -= 32;
  }
  text_layer_set_text(s_day_layer, s_day_buffer);

  static char s_month_buffer[8];
  strftime(s_month_buffer, sizeof(s_month_buffer), "%b", tick_time);
  for (int i = 0; s_month_buffer[i] != '\0'; i++) {
    if(s_month_buffer[i] >= 'a' && s_month_buffer[i] <= 'z') s_month_buffer[i] -= 32;
  }
  text_layer_set_text(s_month_layer, s_month_buffer);
  
#if defined(PBL_HEALTH)
  update_health();
#endif
}

static void tick_handler(struct tm *tick_time, TimeUnits units_changed) {
  if(units_changed & MINUTE_UNIT) update_time();

  if (tick_time->tm_sec % 10 == 0) {
    s_live_blink_state = true;
    if(s_bg_layer) layer_mark_dirty(s_bg_layer);
  } else if (tick_time->tm_sec % 10 == 1) {
    s_live_blink_state = false;
    if(s_bg_layer) layer_mark_dirty(s_bg_layer);
  }
}

static void draw_3d_panel(GContext *ctx, GRect rect) {
  int cr = 8; 
  
#if defined(PBL_COLOR)
  graphics_context_set_fill_color(ctx, GColorBlack);
  graphics_fill_rect(ctx, GRect(rect.origin.x, rect.origin.y, rect.size.w + 1, rect.size.h + 2), cr, GCornersAll);
  
  graphics_context_set_fill_color(ctx, GColorWhite);
  graphics_fill_rect(ctx, GRect(rect.origin.x - 1, rect.origin.y - 1, rect.size.w + 1, rect.size.h + 1), cr, GCornersAll);
  
  graphics_context_set_fill_color(ctx, GColorDarkGray);
  graphics_fill_rect(ctx, rect, cr, GCornersAll);
  
  graphics_context_set_fill_color(ctx, GColorLightGray);
  graphics_fill_rect(ctx, GRect(rect.origin.x + 1, rect.origin.y + 1, rect.size.w - 2, rect.size.h - 2), cr - 1, GCornersAll);
  
  graphics_context_set_fill_color(ctx, GColorBlack);
  graphics_fill_rect(ctx, GRect(rect.origin.x + 1, rect.origin.y + 1, rect.size.w - 3, rect.size.h - 3), cr - 1, GCornersAll);
  
  graphics_context_set_fill_color(ctx, C_PANEL_BG);
  graphics_fill_rect(ctx, GRect(rect.origin.x + 2, rect.origin.y + 2, rect.size.w - 4, rect.size.h - 4), cr - 2, GCornersAll);
#else
  graphics_context_set_fill_color(ctx, GColorBlack);
  graphics_fill_rect(ctx, GRect(rect.origin.x, rect.origin.y, rect.size.w + 1, rect.size.h + 2), 8, GCornersAll);
  graphics_context_set_fill_color(ctx, GColorWhite);
  graphics_fill_rect(ctx, GRect(rect.origin.x - 1, rect.origin.y - 1, rect.size.w + 1, rect.size.h + 1), 8, GCornersAll);
  graphics_context_set_fill_color(ctx, GColorBlack);
  graphics_fill_rect(ctx, rect, 8, GCornersAll);
#endif
}

static void bg_update_proc(Layer *layer, GContext *ctx) {
  GRect bounds = layer_get_bounds(layer);

#if defined(PBL_COLOR)
  for (int16_t y = 0; y < bounds.size.h; y++) {
    int pos = (y * 100) / bounds.size.h; 
    GColor line_color;

    if (pos < 5)       line_color = GColorWhite;          
    else if (pos < 15) line_color = (y % 2 == 0) ? GColorWhite : GColorLightGray;
    else if (pos < 30) line_color = GColorLightGray;      
    else if (pos < 45) line_color = (y % 2 == 0) ? GColorLightGray : GColorDarkGray;
    else if (pos < 65) line_color = GColorDarkGray;       
    else if (pos < 75) line_color = (y % 2 == 0) ? GColorDarkGray : GColorBlack;
    else if (pos < 85) line_color = GColorBlack;          
    else if (pos < 95) line_color = (y % 2 == 0) ? GColorBlack : GColorDarkGray;
    else               line_color = GColorDarkGray;       

    graphics_context_set_stroke_color(ctx, line_color);
    graphics_draw_line(ctx, GPoint(0, y), GPoint(bounds.size.w, y));
  }
#else
  graphics_context_set_fill_color(ctx, C_CASE_BG);
  graphics_fill_rect(ctx, bounds, 0, GCornerNone);
#endif

  int top_text_x = s_pad_x + P_VAL(0, 24, 18, 0);
  int top_text_y = s_pad_y + P_VAL(0, 4, 4, 0);

#if defined(PBL_COLOR)
  graphics_context_set_text_color(ctx, C_SHADOW);
  graphics_draw_text(ctx, "ATOMLAB", fonts_get_system_font(FONT_LABEL), GRect(top_text_x + 1, top_text_y + 1, 100, 24), GTextOverflowModeWordWrap, GTextAlignmentLeft, NULL);
#endif
  graphics_context_set_text_color(ctx, C_CASE_TEXT);
  graphics_draw_text(ctx, "ATOMLAB", fonts_get_system_font(FONT_LABEL), GRect(top_text_x, top_text_y, 100, 24), GTextOverflowModeWordWrap, GTextAlignmentLeft, NULL);

  int dot_x = s_pad_x + s_panel_w - 24 - P_VAL(0, 24, 18, 0);
  int dot_y = s_pad_y + (s_top_h / 2) - 2 + P_VAL(0, 4, 4, 0);
  
  graphics_context_set_fill_color(ctx, C_SHADOW);
  graphics_fill_rect(ctx, GRect(dot_x - 1, dot_y - 1, 10, 6), 2, GCornersAll);
  graphics_fill_rect(ctx, GRect(dot_x + 11, dot_y - 1, 10, 6), 2, GCornersAll);
  
  GColor color_left = s_leds_swapped ? C_PANEL_ACCENT : C_CASE_ACCENT;
  GColor color_right = s_leds_swapped ? C_CASE_ACCENT : C_PANEL_ACCENT;

  graphics_context_set_fill_color(ctx, color_left);
  graphics_fill_rect(ctx, GRect(dot_x, dot_y, 8, 4), 2, GCornersAll);
  graphics_context_set_fill_color(ctx, color_right);
  graphics_fill_rect(ctx, GRect(dot_x + 12, dot_y, 8, 4), 2, GCornersAll);

  int upper_y = s_pad_y + s_top_h;
  int mid_y = upper_y + s_upper_h;
  int lower_y = mid_y + s_mid_h;
  
  draw_3d_panel(ctx, GRect(s_pad_x, upper_y, s_panel_w, s_upper_h));

  int sync_center_x = s_pad_x + (s_panel_w / 2);
  int sync_led_offset = P_VAL(30, 36, 24, 22);
  graphics_context_set_fill_color(ctx, GColorBlack); 
  graphics_fill_circle(ctx, GPoint(sync_center_x - sync_led_offset, upper_y + 10), 4);
  graphics_context_set_fill_color(ctx, C_SYNC_GREEN);
  graphics_fill_circle(ctx, GPoint(sync_center_x - sync_led_offset, upper_y + 10), 3);

  if (s_live_blink_state) {
    int live_dot_offset = P_VAL(52, 54, 52, 52); 
    int live_dot_y = mid_y + P_VAL(16, 18, 12, 11);
    graphics_context_set_fill_color(ctx, C_CASE_ACCENT);
    graphics_fill_circle(ctx, GPoint(s_pad_x + s_panel_w - live_dot_offset, live_dot_y), 3);
  }

  if (!s_quick_view_active) {
    draw_3d_panel(ctx, GRect(s_pad_x, lower_y, s_panel_w, s_lower_h));

    int bat_radius = P_VAL(16, 16, 10, 10);
    int bat_center_x = s_pad_x + (bat_radius * 2) + P_VAL(4, 6, 2, 4);
    int bat_center_y = lower_y + P_VAL(8, 8, 6, 8) + bat_radius;
    GRect bat_rect = GRect(bat_center_x - bat_radius, bat_center_y - bat_radius, bat_radius * 2, bat_radius * 2);
    
    int num_segments = 10;
    int segment_angle = TRIG_MAX_ANGLE / num_segments;
    int gap = TRIG_MAX_ANGLE / 35; 
    int thickness = P_VAL(5, 5, 3, 3);
    
    for (int i = 0; i < num_segments; i++) {
      int start_angle = i * segment_angle + gap/2;
      int end_angle = (i + 1) * segment_angle - gap/2;
      GColor seg_color = (s_battery_level >= (i + 1) * 10) ? C_SYNC_GREEN : C_PANEL_MUTED;
      graphics_context_set_fill_color(ctx, seg_color);
      graphics_fill_radial(ctx, bat_rect, GOvalScaleModeFitCircle, thickness, start_angle, end_angle);
    }

  #if !defined(PBL_HEALTH)
    graphics_context_set_stroke_color(ctx, C_PANEL_ACCENT);
    graphics_context_set_stroke_width(ctx, P_VAL(3, 3, 2, 2));
    
    int wave_x = bat_center_x - bat_radius + P_VAL(2, 2, 0, 0);
    int wave_y = bat_center_y + bat_radius + P_VAL(10, 10, 6, 8);
    int step_x = P_VAL(7, 7, 5, 5);
    int step_y = P_VAL(6, 6, 4, 4);

    graphics_draw_line(ctx, GPoint(wave_x, wave_y), GPoint(wave_x + step_x, wave_y + step_y - 1));
    graphics_draw_line(ctx, GPoint(wave_x + step_x, wave_y + step_y - 1), GPoint(wave_x + step_x*2, wave_y - step_y + 1));
    graphics_draw_line(ctx, GPoint(wave_x + step_x*2, wave_y - step_y + 1), GPoint(wave_x + step_x*3, wave_y + step_y - 1));
    graphics_draw_line(ctx, GPoint(wave_x + step_x*3, wave_y + step_y - 1), GPoint(wave_x + step_x*4, wave_y - step_y + 1));
    graphics_draw_line(ctx, GPoint(wave_x + step_x*4, wave_y - step_y + 1), GPoint(wave_x + step_x*5, wave_y + 2));
  #endif
  }
}

static TextLayer* build_text_layer(GRect rect, GColor text_color, const char *font_key, GTextAlignment alignment) {
  TextLayer *layer = text_layer_create(rect);
  text_layer_set_background_color(layer, GColorClear);
  text_layer_set_text_color(layer, text_color);
  text_layer_set_font(layer, fonts_get_system_font(font_key));
  text_layer_set_text_alignment(layer, alignment);
  return layer;
}

static void main_window_load(Window *window) {
  Layer *window_layer = window_get_root_layer(window);
  GRect bounds = layer_get_bounds(window_layer);

  s_pad_x = P_VAL(8, 28, 22, 4); 
  s_pad_y = P_VAL(6, 18, 12, 0); 
  s_top_h = P_VAL(28, 26, 20, 20); 
  s_mid_h = P_VAL(36, 32, 24, 28);
  s_bot_h = P_VAL(24, 20, 16, 16);

  s_panel_w = bounds.size.w - 2 * s_pad_x;
  int available_h = bounds.size.h - 2 * s_pad_y - s_top_h - s_mid_h - s_bot_h;
  s_upper_h = available_h / 2;
  s_lower_h = available_h - s_upper_h;

  int upper_y = s_pad_y + s_top_h;
  int mid_y = upper_y + s_upper_h;
  int lower_y = mid_y + s_mid_h;
  int bot_y = lower_y + s_lower_h;

  s_bg_layer = layer_create(bounds);
  layer_set_update_proc(s_bg_layer, bg_update_proc);
  layer_add_child(window_layer, s_bg_layer);

  s_day_layer = build_text_layer(GRect(s_pad_x + P_VAL(6, 5, 4, 4), upper_y + P_VAL(2, 0, 0, 0), 45, P_VAL(24, 20, 16, 18)), C_PANEL_TEXT, FONT_LABEL, GTextAlignmentLeft);
  layer_add_child(window_layer, text_layer_get_layer(s_day_layer));

  int sync_center_x = s_pad_x + (s_panel_w / 2);
  int sync_lbl_w = 60;
  int sync_lbl_x = sync_center_x - P_VAL(18, 16, 14, 14); 
  s_label_sync = build_text_layer(GRect(sync_lbl_x, upper_y + P_VAL(2, 1, 1, 1), sync_lbl_w, 15), C_SYNC_GREEN, FONT_TINY, GTextAlignmentLeft);
  text_layer_set_text(s_label_sync, "SYNC OK");
  layer_add_child(window_layer, text_layer_get_layer(s_label_sync));

  int month_w = 44;
  s_month_layer = build_text_layer(GRect(s_pad_x + s_panel_w - month_w - P_VAL(6, 5, 4, 4), upper_y + P_VAL(2, 0, 0, 0), month_w, P_VAL(24, 20, 16, 18)), C_PANEL_MUTED, FONT_LABEL, GTextAlignmentRight);
  layer_add_child(window_layer, text_layer_get_layer(s_month_layer));

  int date_w = P_VAL(40, 36, 30, 26);
  int time_w = s_panel_w - date_w - 6; 
  int time_y = upper_y + P_VAL(16, 18, 16, 16); 
  
  s_time_layer = build_text_layer(GRect(s_pad_x + 2, time_y, time_w, P_VAL(50, 42, 32, 40)), C_PANEL_ACCENT, FONT_TIME, GTextAlignmentCenter);
  layer_add_child(window_layer, text_layer_get_layer(s_time_layer));

  int date_y = time_y + P_VAL(8, 4, 4, 4);
  s_date_layer = build_text_layer(GRect(s_pad_x + s_panel_w - date_w - 4, date_y, date_w, P_VAL(36, 30, 28, 30)), C_PANEL_TEXT, FONT_DATE, GTextAlignmentRight);
  layer_add_child(window_layer, text_layer_get_layer(s_date_layer));

  int mid_inset = P_VAL(0, 10, 8, 0);
  
#if defined(PBL_COLOR)
  TextLayer *s_mode_shadow = build_text_layer(GRect(s_pad_x + mid_inset + 1, mid_y - P_VAL(0, 2, 2, 2) + 1, 110, P_VAL(20, 18, 16, 16)), C_SHADOW, FONT_LABEL, GTextAlignmentLeft);
  text_layer_set_text(s_mode_shadow, "DASHBOARD");
  layer_add_child(window_layer, text_layer_get_layer(s_mode_shadow));
#endif

  s_label_mode = build_text_layer(GRect(s_pad_x + mid_inset, mid_y - P_VAL(0, 2, 2, 2), 110, P_VAL(20, 18, 16, 16)), C_CASE_TEXT, FONT_LABEL, GTextAlignmentLeft);
  text_layer_set_text(s_label_mode, "DASHBOARD");
  layer_add_child(window_layer, text_layer_get_layer(s_label_mode));

  int atm_y = mid_y + P_VAL(20, 16, 12, 14);
  s_label_atm = build_text_layer(GRect(s_pad_x + mid_inset, atm_y, 110, P_VAL(16, 14, 12, 12)), C_CASE_TEXT, FONT_TINY, GTextAlignmentLeft);
  text_layer_set_text(s_label_atm, "ATMOSPHERIC");
  layer_add_child(window_layer, text_layer_get_layer(s_label_atm));

  s_label_lvd = build_text_layer(GRect(s_pad_x + s_panel_w - P_VAL(45, 45, 45, 45), mid_y + 2, 45, P_VAL(20, 18, 16, 18)), C_CASE_ACCENT, FONT_LABEL, GTextAlignmentRight);
  text_layer_set_text(s_label_lvd, "LIVE");
  layer_add_child(window_layer, text_layer_get_layer(s_label_lvd));

  int temp_x = s_pad_x + P_VAL(70, 64, 50, 52); 
  int temp_w = s_panel_w - P_VAL(76, 70, 54, 56);
  
  s_temp_layer = build_text_layer(GRect(temp_x, lower_y + P_VAL(8, 4, 4, 4), temp_w, P_VAL(36, 28, 22, 28)), C_PANEL_TEXT, FONT_TEMP, GTextAlignmentRight);
  text_layer_set_text(s_temp_layer, "18.5°C");
  layer_add_child(window_layer, text_layer_get_layer(s_temp_layer));

  int wind_y = lower_y + P_VAL(40, 32, 26, 32);
  s_wind_layer = build_text_layer(GRect(temp_x, wind_y, temp_w, P_VAL(20, 20, 18, 20)), C_PANEL_MUTED, FONT_SMALL, GTextAlignmentRight);
  text_layer_set_text(s_wind_layer, "W: 4km/h");
  layer_add_child(window_layer, text_layer_get_layer(s_wind_layer));

#if defined(PBL_HEALTH)
  int health_w = temp_x - (s_pad_x + 4); 
  int health_y = lower_y + P_VAL(42, 38, 30, 34);
  s_health_layer = build_text_layer(GRect(s_pad_x + 4, health_y, health_w, 20), C_PANEL_MUTED, P_VAL(FONT_SMALL, FONT_SMALL, FONT_TINY, FONT_SMALL), GTextAlignmentLeft);
  layer_add_child(window_layer, text_layer_get_layer(s_health_layer));
#endif

  int bot_inset = P_VAL(0, 28, 22, 0);
  int bot_text_y = bot_y + P_VAL(2, 4, 2, 1); 
  
  WatchInfoModel model = watch_info_get_model();
  static char s_id_buffer[32]; 
  snprintf(s_id_buffer, sizeof(s_id_buffer), "ID: MDL-%d", model);
  
  s_label_ch = build_text_layer(GRect(s_pad_x + bot_inset, bot_text_y, s_panel_w / 2 - bot_inset, P_VAL(20, 20, 15, 15)), C_CASE_TEXT, FONT_BOT, GTextAlignmentLeft);
  text_layer_set_text(s_label_ch, s_id_buffer);
  layer_add_child(window_layer, text_layer_get_layer(s_label_ch));

  s_label_band = build_text_layer(GRect(s_pad_x + s_panel_w / 2, bot_text_y, s_panel_w / 2 - bot_inset, P_VAL(20, 20, 15, 15)), C_BAND_GREEN, FONT_BOT, GTextAlignmentRight);
  text_layer_set_text(s_label_band, "SECURE");
  layer_add_child(window_layer, text_layer_get_layer(s_label_band));

  update_time();
  battery_callback(battery_state_service_peek());
  
  unobstructed_area_change_handler(0, NULL);
}

static void main_window_unload(Window *window) {
  layer_destroy(s_bg_layer);
  text_layer_destroy(s_time_layer);
  text_layer_destroy(s_date_layer);
  text_layer_destroy(s_day_layer);
  text_layer_destroy(s_month_layer);
  text_layer_destroy(s_temp_layer);
  text_layer_destroy(s_wind_layer);
  text_layer_destroy(s_label_mode);
  text_layer_destroy(s_label_lvd);
  text_layer_destroy(s_label_sync);
  text_layer_destroy(s_label_ch);
  text_layer_destroy(s_label_band);
  text_layer_destroy(s_label_atm);
#if defined(PBL_HEALTH)
  text_layer_destroy(s_health_layer);
#endif
}

static void init() {
  setlocale(LC_ALL, i18n_get_system_locale());
  
  if (persist_exists(MESSAGE_KEY_VIBE_ON_DISCONNECT)) {
    s_vibe_on_disconnect = persist_read_bool(MESSAGE_KEY_VIBE_ON_DISCONNECT);
  }

  s_main_window = window_create();
  window_set_background_color(s_main_window, GColorBlack);
  window_set_window_handlers(s_main_window, (WindowHandlers) {
    .load = main_window_load,
    .unload = main_window_unload
  });
  window_stack_push(s_main_window, true);

  tick_timer_service_subscribe(SECOND_UNIT, tick_handler);
  battery_state_service_subscribe(battery_callback);
  accel_tap_service_subscribe(accel_tap_handler);
  
  unobstructed_area_service_subscribe((UnobstructedAreaHandlers) {
    .change = unobstructed_area_change_handler
  }, NULL);
  
  connection_service_subscribe((ConnectionHandlers) {
    .pebble_app_connection_handler = bluetooth_callback
  });
  
  app_message_register_inbox_received(inbox_received_callback);

#if defined(PBL_HEALTH)
  health_service_events_subscribe(health_handler, NULL);
#endif
  
  const int inbox_size = 128;
  const int outbox_size = 128;
  app_message_open(inbox_size, outbox_size);
  
  bluetooth_callback(connection_service_peek_pebble_app_connection());
}

static void deinit() {
  window_destroy(s_main_window);
  tick_timer_service_unsubscribe();
  battery_state_service_unsubscribe();
  connection_service_unsubscribe();
  accel_tap_service_unsubscribe();
  unobstructed_area_service_unsubscribe();
  app_message_deregister_callbacks();
#if defined(PBL_HEALTH)
  health_service_events_unsubscribe();
#endif
}

int main(void) {
  init();
  app_event_loop();
  deinit();
}