#ifndef UICOMPONENTS_CLASSIC_H
#define UICOMPONENTS_CLASSIC_H

#include <uicomponents/widgets.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Emit a standard text button from a snapshot obtained with uic_widget_info.
 * Roles other than UIC_BUTTON and empty clips produce no commands. Geometry
 * is in logical points and each command carries info->entry.clip. The centered
 * label requests the adapter's default font at 11 pt. As with uic_widgets_paint,
 * consume each command synchronously and keep the snapshot's strings valid. */
void uic_classic_paint_button(const UicWidgetInfo *info, const UicPainter *painter);

#ifdef __cplusplus
}
#endif
#endif
