# =====================================================================
# SO2 - Estacion Margarita (datos horarios 2023)
#   1) Caso 7 vs Observado
#   2) Caso 7 vs Norma primaria SO2 (1 h)
# =====================================================================

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)

# ---- Parametros ------------------------------------------------------

carpeta     <- "C:/Users/sebad/Desktop/Proyecto Chagres"   # CSV y figuras
archivo_csv <- file.path(carpeta, "Consolidado_Modelacion_Casos.csv")
dpi_png     <- 1000

# Norma primaria SO2: D.S. No 104/2018 MMA, art. 5 (1 h); condicion N = 25 C y 1 atm.
# Las normas de 24 h (150) y anual (60 ug/m3N) requieren promedios, no datos horarios.
norma_so2 <- data.frame(
  valor    = 350,
  etiqueta = "Norma primaria SO2 1 h: 350 \u00b5g/m\u00b3N (D.S. N\u00b0104/2018 MMA)"
)

ylab_so2 <- expression(SO[2] ~ "(" * mu * "g/m"^3 * "N)")

# ---- Datos -----------------------------------------------------------
# El CSV mezcla fechas d/m/aaaa H:MM y dd-mm-aaaa HH:MM (siempre dia-mes-anio).
# UTC evita huecos o duplicados por horario de verano.

df <- read_csv(archivo_csv, col_types = cols(date = "c", .default = "d")) %>%
  mutate(date = as.POSIXct(gsub("/", "-", date), format = "%d-%m-%Y %H:%M", tz = "UTC"))

stopifnot("Hay fechas no reconocidas en el CSV" = !anyNA(df$date))

if (any(as.numeric(diff(df$date), units = "hours") != 1)) {
  warning("La serie no es horaria continua: revisar el orden dia-mes de las fechas.")
}

# ---- Funcion ---------------------------------------------------------
# series : vector con nombre (leyenda = columna del CSV)
# colores: un color por serie, en el mismo orden
# norma  : data.frame(valor, etiqueta) o NULL
# banda  : leyenda de la serie con banda P5-P95, o NULL

graficar_time_series <- function(df, series, colores, archivo,
                                 norma = NULL, banda = NULL) {

  colores <- setNames(colores, names(series))

  datos <- df %>%
    select(date, all_of(unname(series))) %>%
    pivot_longer(-date, names_to = "columna", values_to = "valor") %>%
    mutate(serie = factor(columna, levels = series, labels = names(series))) %>%
    arrange(serie)   # la ultima serie queda al frente

  g <- ggplot(datos, aes(date, valor))

  if (!is.null(banda)) {
    p <- quantile(datos$valor[datos$serie == banda], c(0.05, 0.95), na.rm = TRUE, names = FALSE)
    g <- g +
      annotate("rect", xmin = min(datos$date), xmax = max(datos$date),
               ymin = p[1], ymax = p[2], fill = colores[[banda]], alpha = 0.2) +
      geom_hline(yintercept = p, colour = colores[[banda]], linetype = "dashed", linewidth = 0.4)
  }

  g <- g + geom_point(aes(colour = serie), size = 0.6, alpha = 0.6, na.rm = TRUE)

  if (!is.null(norma)) {
    g <- g +
      geom_hline(data = norma, aes(yintercept = valor, linetype = etiqueta),
                 colour = "#B2182B", linewidth = 0.7) +
      scale_linetype_manual(values = "dashed")
  }

  g <- g +
    scale_colour_manual(values = colores) +
    scale_x_datetime(date_breaks = "3 months", date_labels = "%b-%Y", expand = c(0, 0)) +
    scale_y_continuous(expand = expansion(mult = c(0.02, 0.05))) +
    labs(x = NULL, y = ylab_so2) +
    guides(
      colour   = guide_legend(order = 1, override.aes = list(size = 2.5, alpha = 1)),
      linetype = guide_legend(order = 2)
    ) +
    theme_minimal(base_size = 12) +
    theme(legend.position = "bottom", legend.title = element_blank())

  ggsave(archivo, g, width = 10, height = 5, dpi = dpi_png, bg = "white")
  message("Guardado: ", archivo)
  invisible(archivo)
}

# ---- Figuras ---------------------------------------------------------

graficar_time_series(
  df,
  series  = c("Caso 7 (modelado)" = "Caso_7_Modelado", "Observado" = "SO2_obs_margarita"),
  colores = c("#0072B2", "#D55E00"),
  archivo = file.path(carpeta, "Serie_Margarita_SO2_Caso7_vs_Observado.png")
)

graficar_time_series(
  df,
  series  = c("Caso 7 (modelado)" = "Caso_7_Modelado"),
  colores = "#0072B2",
  archivo = file.path(carpeta, "Serie_Margarita_SO2_Caso7_vs_Norma_Primaria.png"),
  norma   = norma_so2
)
