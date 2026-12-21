object FieldForm: TFieldForm
  Left = 0
  Top = 0
  Caption = #25253#20215#21333#23383#27573#36873#22411#21488
  ClientHeight = 740
  ClientWidth = 1280
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Constraints.MinHeight = 779
  Constraints.MinWidth = 1296
  Position = poScreenCenter
  OnCreate = FormCreate
  OnClose = FormClose
  OnResize = FormResize
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 118
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 24
      Top = 12
      Width = 340
      Height = 34
      Caption = #19968#21015#19968#21015#30475#65306#23427#21040#24213#23384#20102#20160#20040
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 24
      Top = 54
      Width = 1220
      Height = 26
      Caption = #24314#34920#26102#36873#38169#31867#22411#65292#19977#20010#26376#21518#25165#21457#29616#65306#37329#39069#23569#20102#20998#12289#20013#25991#21464#20102#38382#21495#12289'NULL '#34987#24403#25104' 0'#12289#22791#27880#34987#25130#26029#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 3355443
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Anchors = [akLeft, akTop, akRight]
      Left = 24
      Top = 84
      Width = 1220
      Height = 24
      Caption = #36825#24352#34920#25226'"'#20889#36827#21435#30340'"'#21644'"'#35835#20986#26469#30340'"'#24182#25490#25918#65292' disagreements '#19968#30524#21487#35265#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6710886
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 118
    Width = 1280
    Height = 58
    Align = alTop
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 1
    object btnBuild: TButton
      Left = 20
      Top = 12
      Width = 168
      Height = 36
      Caption = #9312' '#24314#34920#24182#20889#20837#26679#20363
      TabOrder = 0
      OnClick = On_Build
    end
    object btnCompare: TButton
      Left = 196
      Top = 12
      Width = 140
      Height = 36
      Caption = #9313' '#31867#22411#23545#29031
      TabOrder = 1
      OnClick = On_Compare
    end
    object btnNull: TButton
      Left = 344
      Top = 12
      Width = 150
      Height = 36
      Caption = #9314' NULL '#19977#24577
      TabOrder = 2
      OnClick = On_Null
    end
    object btnRefuse: TButton
      Left = 502
      Top = 12
      Width = 150
      Height = 36
      Caption = #9315' '#25298#32477#23454#39564
      TabOrder = 3
      OnClick = On_Refuse
    end
    object btnBig: TButton
      Left = 660
      Top = 12
      Width = 160
      Height = 36
      Caption = #9316' '#22823#23383#27573#20195#20215
      TabOrder = 4
      OnClick = On_Big
    end
  end
  object pnlCard: TPanel
    Left = 700
    Top = 176
    Width = 340
    Height = 540
    Align = alRight
    BevelOuter = bvNone
    Color = 15335144
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 20
      Top = 18
      Width = 300
      Height = 62
      AutoSize = False
      Caption = #36824#27809#26377#26679#20363#25968#25454
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4227200
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 20
      Top = 88
      Width = 300
      Height = 56
      AutoSize = False
      Caption = #28857#12300#9312' '#24314#34920#24182#20889#20837#26679#20363#12301#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6710886
      Font.Height = -15
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoDetail: TMemo
      Left = 20
      Top = 152
      Width = 300
      Height = 360
      BorderStyle = bsNone
      Color = 15335144
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 3355443
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
    end
  end
  object sgCells: TStringGrid
    Left = 0
    Top = 176
    Width = 940
    Height = 540
    Align = alClient
    ColCount = 6
    ColWidths = (
      116
      150
      152
      186
      56
      280)
    DefaultRowHeight = 26
    FixedCols = 0
    RowCount = 2
    FixedRows = 1
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect]
    TabOrder = 3
    OnSelectCell = Grid_Select
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 712
    Width = 1280
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
end
