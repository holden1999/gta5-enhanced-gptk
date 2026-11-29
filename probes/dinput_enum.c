/* List the DirectInput game controllers that a Windows program sees in this prefix.
 * Build: x86_64-w64-mingw32-gcc -O2 dinput_enum.c -o dinput_enum.exe -ldinput8 -ldxguid */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dinput.h>
#include <stdio.h>

static BOOL CALLBACK list_device(const DIDEVICEINSTANCEA *inst, VOID *ctx)
{
    (void)ctx;
    printf("%s\t%s\n", inst->tszProductName, inst->tszInstanceName);
    return DIENUM_CONTINUE;
}

int main(void)
{
    IDirectInput8A *di = NULL;
    HRESULT hr;

    hr = DirectInput8Create(GetModuleHandleA(NULL), DIRECTINPUT_VERSION,
                            &IID_IDirectInput8A, (void **)&di, NULL);
    if (FAILED(hr)) {
        printf("DirectInput8Create failed 0x%08lx\n", (unsigned long)hr);
        return 1;
    }

    hr = IDirectInput8_EnumDevices(di, DI8DEVCLASS_GAMECTRL, list_device, NULL,
                                   DIEDFL_ATTACHEDONLY);
    if (FAILED(hr))
        printf("EnumDevices failed 0x%08lx\n", (unsigned long)hr);

    IDirectInput8_Release(di);
    return 0;
}
