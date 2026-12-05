#include <uicomponents/classic.h>

#include <cstring>

struct Recording {
    unsigned fills;
    bool label;
};

static void record(void *data, const UicDrawCommand *command)
{
    auto &recording = *static_cast<Recording *>(data);
    if (command->kind == UIC_FILL_RECT) ++recording.fills;
    if (command->kind == UIC_TEXT)
        recording.label = command->centered && std::strcmp(command->text, "Dock Tree") == 0;
}

int main()
{
    UicContext *ui = uic_create(160, 60);
    if (!ui) return 1;
    const UicId button = uic_button(ui, {UIC_NONE, {10, 10, 112, 26}, "Dock Tree", nullptr},
                                   nullptr, nullptr);
    UicWidgetInfo info;
    Recording recording{};
    const UicPainter painter{&recording, record};
    if (button && uic_widget_info(ui, button, &info))
        uic_classic_paint_button(&info, &painter);
    uic_destroy(ui);
    return recording.fills == 6 && recording.label ? 0 : 1;
}
