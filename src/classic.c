#include <uicomponents/classic.h>

static void fill(const UicPainter *painter, UicRect clip, UicRect bounds, uint32_t color)
{
    painter->draw(painter->data, &(UicDrawCommand){
        .kind = UIC_FILL_RECT, .bounds = bounds, .clip = clip, .color = color
    });
}

static void paint_focus(const UicPainter *painter, UicRect bounds, UicRect clip, uint32_t ink)
{
    for (float column = 4; column < bounds.width - 4; column += 2) {
        fill(painter, clip, (UicRect){bounds.x + column, bounds.y + 3, 1, 1}, ink);
        fill(painter, clip, (UicRect){bounds.x + column, bounds.y + bounds.height - 4, 1, 1}, ink);
    }
    for (float row = 5; row < bounds.height - 4; row += 2) {
        fill(painter, clip, (UicRect){bounds.x + 4, bounds.y + row, 1, 1}, ink);
        fill(painter, clip, (UicRect){bounds.x + bounds.width - 5, bounds.y + row, 1, 1}, ink);
    }
}

void uic_classic_paint_button(const UicWidgetInfo *info, const UicPainter *painter)
{
    const UicEntry *entry = &info->entry;
    const UicRect bounds = entry->bounds, clip = entry->clip;
    if (info->role != UIC_BUTTON || clip.width <= 0 || clip.height <= 0
        || bounds.width < 3 || bounds.height < 3) return;

    const UicRect inner = {bounds.x + 1, bounds.y + 1, bounds.width - 2, bounds.height - 2};
    const uint32_t face = entry->pressed ? 0xffdadada
        : entry->enabled && entry->hovered ? 0xfff5f5f5 : 0xffededed;
    const uint32_t upper = entry->pressed ? 0xff777777 : 0xffffffff;
    const uint32_t lower = entry->pressed ? 0xffffffff : 0xff707070;
    fill(painter, clip, bounds, 0xffa0a0a0);
    fill(painter, clip, inner, face);
    fill(painter, clip, (UicRect){inner.x, inner.y, inner.width, 1}, upper);
    fill(painter, clip, (UicRect){inner.x, inner.y, 1, inner.height}, upper);
    fill(painter, clip, (UicRect){inner.x, inner.y + inner.height - 1, inner.width, 1}, lower);
    fill(painter, clip, (UicRect){inner.x + inner.width - 1, inner.y, 1, inner.height}, lower);

    const uint32_t ink = entry->enabled ? 0xff000000 : 0xff808080;
    const float inset = 4, shift = entry->pressed ? 1 : 0;
    if (entry->label && entry->label[0] && bounds.width > 2 * inset && bounds.height > 2 * inset) {
        painter->draw(painter->data, &(UicDrawCommand){
            .kind = UIC_TEXT, .clip = clip, .color = ink, .text = entry->label,
            .bounds = {bounds.x + inset + shift, bounds.y + inset + shift,
                       bounds.width - 2 * inset, bounds.height - 2 * inset},
            .font_size = 11, .centered = true
        });
    }

    if (entry->focused) paint_focus(painter, bounds, clip, ink);
}
