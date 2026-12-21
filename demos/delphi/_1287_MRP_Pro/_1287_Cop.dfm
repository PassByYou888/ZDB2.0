object Cop_Form: TCop_Form
  Left = 0
  Top = 0
  Caption = #21103#20135#29289' / '#32852#20135#21697
  ClientHeight = 700
  ClientWidth = 1240
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1240
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 180
      Height = 28
      Caption = #21103#20135#29289' / '#32852#20135#21697
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 1200
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#19968#27425#25237#26009#21516#26102#20135#20986#20004#20010#19996#35199#26102#65292#25226'"'#39034#24102#20986#26469#30340#37027#20010'"'#30331#35760#22312#36825#37324#12290#23427#30340#20272#20540#20174#24037#21333#25104#26412#37324#25187#36208#65292#25152#20197#20027#20135#21697#21333#20215#20250#36319#30528#38477#65307#21103#20135#29289#20840#37096#20837#24211#20043#21069#65292#20027#20135#21697#30340#26368#21518#19968#27425#20837#24211#20250#34987#25318#20303#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 670
    Width = 1240
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 16
      Top = 6
      Width = 1200
      Height = 18
      AutoSize = False
      Caption = '--'
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlBody: TPanel
    Left = 0
    Top = 64
    Width = 1240
    Height = 606
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblMoCap: TLabel
      Left = 16
      Top = 8
      Width = 300
      Height = 18
      Caption = #24037#21333#65288#24050#19979#36798' / '#29983#20135#20013' / '#24050#23436#24037#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object sgMo: TStringGrid
      Left = 16
      Top = 30
      Width = 438
      Height = 552
      Anchors = [akLeft, akTop, akBottom]
      ColCount = 5
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      TabOrder = 0
      OnSelectCell = sgMoSelectCell
    end
    object lblCopCap: TLabel
      Left = 476
      Top = 8
      Width = 300
      Height = 18
      Caption = #35813#24037#21333#30340#21103#20135#29289
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object sgCop: TStringGrid
      Left = 476
      Top = 30
      Width = 740
      Height = 320
      Anchors = [akLeft, akTop, akRight]
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      TabOrder = 1
      OnSelectCell = sgCopSelectCell
    end
    object pnlEdit: TPanel
      Left = 476
      Top = 362
      Width = 740
      Height = 220
      Anchors = [akLeft, akTop, akRight]
      BevelOuter = bvLowered
      Color = 16448250
      ParentBackground = False
      ParentColor = False
      TabOrder = 2
      object lblMat: TLabel
        Left = 16
        Top = 14
        Width = 80
        Height = 17
        Caption = #21103#20135#29289#29289#26009
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -13
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblQty: TLabel
        Left = 300
        Top = 14
        Width = 80
        Height = 17
        Caption = #25972#21333#20135#20986#37327
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -13
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblMemo: TLabel
        Left = 444
        Top = 14
        Width = 30
        Height = 17
        Caption = #22791#27880
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -13
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblUnitCap: TLabel
        Left = 16
        Top = 78
        Width = 80
        Height = 17
        Caption = #20272#20540#21333#20215
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -13
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblUnitV: TLabel
        Left = 96
        Top = 78
        Width = 200
        Height = 17
        Caption = '--'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -13
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object cbMat: TComboBox
        Left = 16
        Top = 36
        Width = 270
        Height = 25
        Style = csDropDownList
        TabOrder = 0
        OnChange = cbMatChange
      end
      object edQty: TEdit
        Left = 300
        Top = 36
        Width = 120
        Height = 25
        TabOrder = 1
      end
      object edMemo: TEdit
        Left = 444
        Top = 36
        Width = 270
        Height = 25
        TabOrder = 2
      end
      object btnNew: TButton
        Left = 16
        Top = 116
        Width = 120
        Height = 32
        Caption = #26032#22686#19968#34892
        TabOrder = 3
        OnClick = btnNewClick
      end
      object btnSave: TButton
        Left = 148
        Top = 116
        Width = 120
        Height = 32
        Caption = #20445#23384
        TabOrder = 4
        OnClick = btnSaveClick
      end
      object btnDel: TButton
        Left = 280
        Top = 116
        Width = 120
        Height = 32
        Caption = #21024#38500
        TabOrder = 5
        OnClick = btnDelClick
      end
      object btnRecv: TButton
        Left = 412
        Top = 116
        Width = 200
        Height = 32
        Caption = #25353#20135#20986#37327#20840#37096#20837#24211
        TabOrder = 6
        OnClick = btnRecvClick
      end
      object lblNote: TLabel
        Left = 16
        Top = 158
        Width = 700
        Height = 52
        AutoSize = False
        Caption = #35828#26126#65306#21333#20215#21462#35813#29289#26009#24403#21069#30340#26631#20934#25104#26412#65288#33258#21046#20214#25353' BOM '#25240#31639#65289#65292#20445#23384#26102#20923#32467#65292#20043#21518#25913#20215#19981#24433#21709#24050#30331#35760#30340#25209#27425#12290#20837#24211#20889#20837#25104#21697#20179' FG'#65292#24182#25226#21516#31561#37329#39069#20174#24037#21333#25104#26412#27744#37324#25187#25481#12290
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        WordWrap = True
        ParentFont = False
      end
    end
  end
end
