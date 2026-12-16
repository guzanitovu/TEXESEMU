//
//  luna_lib.h — interfaz C de Luna (Lua/Python/XML → .tns), usada desde Swift.
//
#ifndef LUNA_LIB_H
#define LUNA_LIB_H

#ifdef __cplusplus
extern "C" {
#endif

/// Igual que main() de luna: argv = ["luna", entrada1, entrada2…, salida.tns]. Devuelve 0 si todo fue bien.
int luna_main(int argc, char *argv[]);
/// Mensajes generados durante la ultima conversion.
const char *luna_get_log(void);
void luna_clear_log(void);

#ifdef __cplusplus
}
#endif

#endif
